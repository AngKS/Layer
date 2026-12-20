#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

roots=(Layer LayerClip LayerTests LayerUITests Tools/LayerMCP)
for root in "${roots[@]}"; do
  [ -d "$root" ] || { echo "check-swift-hygiene: $root is missing" >&2; exit 2; }
done

work="$(mktemp)"
trap 'rm -f "$work"' EXIT

status=0
command grep -rn --include='*.swift' --exclude-dir=.build 'swiftlint:disable' "${roots[@]}" >"$work" || status=$?
[ "$status" -le 1 ] || { echo "check-swift-hygiene: the search failed (grep exited $status)" >&2; exit 2; }

hits=$(wc -l <"$work" | tr -d ' ')
if [ "$hits" -ne 0 ]; then
  cat "$work" >&2
  echo "swiftlint:disable: $hits" >&2
  exit 1
fi
echo "swiftlint:disable: 0"

if command -v swiftlint >/dev/null; then
  swiftlint lint --quiet
  echo "swiftlint: 0 violations"
fi
