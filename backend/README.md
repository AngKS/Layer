# layer-flow-backend

Backend for **Layer** Flow Engine prototype sharing and the **LayerClip** App Clip.
Cloudflare Workers + R2 (+ one SQLite-backed Durable Object for upload rate limiting).
Spec: [`backend-appclip-spec.md`](backend-appclip-spec.md). Deploying: [`docs/DEPLOY.md`](docs/DEPLOY.md).

## API

| Method | Path | Auth | Notes |
|---|---|---|---|
| GET/HEAD | `/.well-known/apple-app-site-association` (also `/apple-app-site-association`) | public | `application/json`, `Cache-Control: public, max-age=3600`, never redirects. 503 until `APPLE_TEAM_ID` + `APP_BUNDLE_ID` are configured. |
| POST | `/v1/prototypes` | **`Authorization: Bearer <UPLOAD_TOKEN>`** | Body: gzipped (recommended) or plain FlowPrototypeBundle JSON. `Content-Type: application/octet-stream` or `application/json`. Optional `X-Layer-Client-Version`. → `201 {id,url,expiresAt,deleteToken}` |
| GET/HEAD | `/v1/prototypes/:id` | public (the unguessable id is the capability) | Stored gzip bytes, `Content-Encoding: gzip`, `Cache-Control: public, max-age=86400, immutable` (capped at time-to-expiry), `ETag: "<sha256>"`, 304 on `If-None-Match`. 404 unknown/expired, 410 revoked. |
| DELETE | `/v1/prototypes/:id` | `Authorization: Bearer <deleteToken>` (`dt_…`, per prototype) | 204, then GET → 410. 401 missing/non-`dt_` token, 403 wrong token. |
| GET/HEAD | `/p/:id`, `/p` | public | Tiny HTML: OG tags, `apple-itunes-app` App Clip card meta (once `APP_STORE_ID` is set), "open on iPhone/iPad" text for other devices. 404/410 pages. |
| GET | `/v1/admin/prototypes/:id` | `Bearer <ADMIN_TOKEN>` | Optional moderation (404 unless `ADMIN_TOKEN` set). Shows sha256/createdAt/expiresAt/state. |
| POST | `/v1/admin/prototypes/:id/revoke`, `/v1/admin/sha256/:hash/revoke` | `Bearer <ADMIN_TOKEN>` | Revoke one share, or every share with identical content. |
| GET | `/healthz` | public | `{"ok":true}` |

Errors are JSON: `{"error":"<code>","message":"…"}`.

### Upload validation
* Compressed body ≤ `MAX_UPLOAD_BYTES` (5 MiB = 5,242,880), enforced from `Content-Length` *and* while streaming → 413 `payload_too_large`.
* gzip is detected by magic bytes (works whether or not a proxy keeps `Content-Encoding`); plain JSON is gzipped server-side, so storage and GET are always gzip.
* Decompressed size ≤ `MAX_DECOMPRESSED_BYTES` (25 MiB) to stop gzip bombs → 413 `decompressed_too_large`.
* Must be a JSON **object** with integer `schemaVersion === 1` (400 if missing/non-integer, 422 for another version). Otherwise schema-agnostic. `title` (≤120 chars) is kept for the share page.

### Auth model (three token types, never interchangeable)
| Token | Where it lives | Accepted only on |
|---|---|---|
| `UPLOAD_TOKEN` (+ optional `UPLOAD_TOKEN_PREVIOUS` for rotation) | Worker secret; embedded in the Layer iPad/iPhone app build | `POST /v1/prototypes` |
| `deleteToken` (`dt_` + 32 base62, ~190 bits) | Generated per upload, returned once; server stores only its SHA-256 | `DELETE /v1/prototypes/:id` for that one id |
| `ADMIN_TOKEN` (optional) | Worker secret; operator only | `/v1/admin/*` |

* Uploads **fail closed (503)** if `UPLOAD_TOKEN` is unset, shorter than 32 chars, contains whitespace, or starts with `dt_`.
* A `dt_…` bearer on POST → 401; a non-`dt_` bearer on DELETE → 401; admin is disabled if `ADMIN_TOKEN` equals an upload token.
* Comparisons are constant-time (SHA-256 both sides + `crypto.subtle.timingSafeEqual`, all candidates checked); tokens are never logged or echoed. Missing/invalid → `401` with `WWW-Authenticate: Bearer realm=…`.
* Auth runs before rate limiting and before the body is read, so unauthenticated calls cost no quota or R2 ops.

**Tradeoffs**
* The upload token ships inside the app binary, so a determined attacker can extract it. It blocks casual/scripted abuse and is rotatable, but it is not per-user auth. The real upgrade is verifying Apple **App Attest** (`X-Layer-App-Attest` is reserved; currently ignored). Per-IP rate limits apply regardless.
* `GET /v1/prototypes/:id` stays **public**: LayerClip must fetch it with no credentials (an App Clip has no login and must not embed the upload secret), and share links are meant for anyone holding them. The 12-char base62 id (~71 bits) is the capability, like an unlisted link. Consequences: anyone with the link can read the prototype until expiry/revocation, and since responses are `immutable` for up to a day, a client that already cached it may keep showing it after revocation (new fetches get 410 immediately).

### Storage layout (R2 bucket `layer-flow-prototypes`)
* `p/<id>`: gzip bundle. customMetadata: `sha256`, `createdAt`, `expiresAt`, `deleteTokenHash`, `schemaVersion`, `sizeBytes`, `title` (URI-encoded), `clientVersion`.
* `sha256/<hash>/<id>`: empty moderation index (purge all identical copies).
* `revoked/<id>`: tombstone JSON `{id, sha256, createdAt, revokedAt, reason}` → drives 410.
* Expiry: `expiresAt` is authoritative in the Worker (404 + eager delete); R2 lifecycle rules remove leftovers (see DEPLOY.md).

### Rate limits
* POST: `POST_LIMIT_PER_HOUR` (30) per IP (IPv6 grouped per /64), sliding 1-hour window in Durable Object `UploadRateLimiter`. 429 + `Retry-After`.
* GET/DELETE and `/p/*`: 120 req / 60 s per IP via the Workers Rate Limiting binding (per Cloudflare location; fails open). 429 + `Retry-After: 60`.

## Development

Requires Node ≥ 22.19 (Wrangler 4). On this VM: `export PATH=~/.local/node22/bin:$PATH`.

```sh
npm install                       # .npmrc sets legacy-peer-deps (npm 10 resolver bug with vitest peers)
cp .dev.vars.example .dev.vars    # fake local values only; .dev.vars is gitignored
npm run dev                       # http://localhost:8787, local R2/DO/rate limiter, no Cloudflare account needed
UPLOAD_TOKEN=$(grep ^UPLOAD_TOKEN= .dev.vars | cut -d= -f2) scripts/smoke.sh   # end-to-end curl checks
npm run typecheck && npm test     # tests run inside workerd via @cloudflare/vitest-plugin
npm run check                     # typecheck + tests + `wrangler deploy --dry-run` (bundles, uploads nothing)
```

Upload from the command line:
```sh
gzip -c bundle.json | curl -X POST http://localhost:8787/v1/prototypes \
  -H "Authorization: Bearer $UPLOAD_TOKEN" -H 'Content-Type: application/octet-stream' \
  -H 'Content-Encoding: gzip' -H 'X-Layer-Client-Version: 1.0' --data-binary @-
```
