#!/usr/bin/env bash
# End-to-end smoke test against a running Worker (default: local `npm run dev`).
# Usage: UPLOAD_TOKEN=... BASE=http://localhost:8787 scripts/smoke.sh
# Never pass a production token on a shared terminal; this script does not print it.
set -euo pipefail
BASE=${BASE:-http://localhost:8787}
: "${UPLOAD_TOKEN:?set UPLOAD_TOKEN (read from .dev.vars for local)}"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
check() { [[ "$2" == "$3" ]] && echo "ok   $1 ($2)" || { echo "FAIL $1: got $2 want $3"; exit 1; }; }

curl -s -D "$tmp/aasa.h" -o "$tmp/aasa.json" "$BASE/.well-known/apple-app-site-association"
check "AASA status" "$(head -1 "$tmp/aasa.h" | awk '{print $2}')" 200
grep -qi '^content-type: application/json' "$tmp/aasa.h" && echo "ok   AASA content-type"

printf '{"schemaVersion":1,"title":"Smoke test","startScreenID":"s1","tokens":{},"components":[],"screens":[],"assets":[]}' | gzip -c > "$tmp/b.gz"
check "POST without token" "$(code -X POST -H 'Content-Type: application/octet-stream' --data-binary @"$tmp/b.gz" "$BASE/v1/prototypes")" 401
check "POST wrong token" "$(code -X POST -H 'Authorization: Bearer ut_wrong_wrong_wrong_wrong_wrong_wrong' -H 'Content-Type: application/octet-stream' --data-binary @"$tmp/b.gz" "$BASE/v1/prototypes")" 401
curl -s -o "$tmp/create.json" -w '%{http_code}' -X POST "$BASE/v1/prototypes" \
  -H "Authorization: Bearer $UPLOAD_TOKEN" -H 'Content-Type: application/octet-stream' \
  -H 'Content-Encoding: gzip' -H 'X-Layer-Client-Version: smoke' --data-binary @"$tmp/b.gz" > "$tmp/create.code"
check "POST create" "$(cat "$tmp/create.code")" 201
id=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["id"])' "$tmp/create.json")
dt=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["deleteToken"])' "$tmp/create.json")
echo "     id=$id url=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["url"])' "$tmp/create.json")"

# Like URLSession: advertise gzip so the edge passes the stored bytes through untouched.
curl -s -H "Accept-Encoding: gzip" -D "$tmp/get.h" -o "$tmp/get.gz" "$BASE/v1/prototypes/$id"
check "GET status" "$(head -1 "$tmp/get.h" | awk '{print $2}')" 200
cmp -s "$tmp/get.gz" "$tmp/b.gz" && echo "ok   GET returns exact uploaded gzip bytes" || { echo "FAIL GET bytes differ"; exit 1; }
grep -iE '^(content-encoding|cache-control|etag):' "$tmp/get.h" | sed 's/^/     /'
etag=$(grep -i '^etag:' "$tmp/get.h" | cut -d' ' -f2 | tr -d '\r')
check "GET If-None-Match" "$(code -H "If-None-Match: $etag" "$BASE/v1/prototypes/$id")" 304
check "GET /p/:id" "$(code "$BASE/p/$id")" 200
check "DELETE with upload token" "$(code -X DELETE -H "Authorization: Bearer $UPLOAD_TOKEN" "$BASE/v1/prototypes/$id")" 401
check "DELETE with delete token" "$(code -X DELETE -H "Authorization: Bearer $dt" "$BASE/v1/prototypes/$id")" 204
check "GET after revoke" "$(code "$BASE/v1/prototypes/$id")" 410
check "/p after revoke" "$(code "$BASE/p/$id")" 410
check "unknown id" "$(code "$BASE/v1/prototypes/AAAAAAAAAAAA")" 404
echo "smoke: all checks passed"
