# Deploying layer-flow-backend

## Current deployment (2026-12-20)

| | |
|---|---|
| Base URL | `https://layer-flow-backend.angkahshin.workers.dev` (free workers.dev host, Cloudflare account angkahshin@gmail.com) |
| R2 bucket | `layer-flow-prototypes` with lifecycle rules `p/` 31d, `sha256/` 31d, `revoked/` 90d |
| Apple | Team `2A24G6YRY3`, app `kahshin.Layer`, clip `kahshin.Layer.Clip` (AASA live; Apple CDN has it) |
| Secrets | `UPLOAD_TOKEN` set (copy only in `~/.layer-secrets/upload-token` on the build VM, mode 600). No `ADMIN_TOKEN`. |
| App Store ID | `6835678730` (enables the App Clip Smart App Banner on `/p` and active share pages). |
| Pending | Register the default App Clip experience in App Store Connect and verify on devices. Optional custom domain later. |

Moving to a custom domain later changes share URLs and the apps' Associated Domains (needs an app update).

Every further step that touches Cloudflare, DNS, or Apple needs the owner's approval and real values.

## 1. What you (the Layer owner) must provide

| # | Item | Used for | Where it goes |
|---|---|---|---|
| 1 | **Domain** (a hostname in a zone on your Cloudflare account) | AASA host, share links `https://<domain>/p/<id>`, App Clip experience URL | `PUBLIC_BASE_URL` var + `routes` custom domain in `wrangler.jsonc` |
| 2 | **Apple Team ID** (10 chars, developer.apple.com → Membership) | AASA `appclips.apps` + `applinks.appIDs` | `APPLE_TEAM_ID` var |
| 3 | **Final app bundle ID** of Layer | AASA `appIDs`; App Clip defaults to `<bundle>.Clip` | `APP_BUNDLE_ID` var |
| 4 | App Clip bundle ID, **only if** not `<bundle>.Clip` | AASA + share-page meta | `APP_CLIP_BUNDLE_ID` var |
| 5 | **App Store ID** (numeric; App Store Connect → App Information → Apple ID) | `<meta name="apple-itunes-app">` App Clip card on `/p/*` | `APP_STORE_ID` var |
| 6 | **Upload token**: you generate it; never paste it in chat or commit it | `Authorization: Bearer` on POST | `wrangler secret put UPLOAD_TOKEN` + the Layer app build |
| 7 | Optional admin token (moderation) | `/v1/admin/*` | `wrangler secret put ADMIN_TOKEN` |
| 8 | Cloudflare account + approval to create the R2 bucket and Worker | Hosting | `wrangler login` |

Cost note: at the spec's Beta/Indie scale (≤ ~1 GB stored, ≤ ~5 GB egress) usage should fit
Cloudflare's free allowances (R2 has no egress fees; SQLite Durable Objects and the Rate Limiting
binding are on the Workers Free plan). Confirm current pricing first; enabling R2 requires a payment
method on the account.

## 2. One-time setup (after approval)

```sh
export PATH=~/.local/node22/bin:$PATH
npx wrangler login
npx wrangler r2 bucket create layer-flow-prototypes
# Backstop for the Worker's own expiry check (keep in sync with EXPIRY_DAYS=30).
npx wrangler r2 bucket lifecycle add layer-flow-prototypes expire-prototypes p/ --expire-days 31
npx wrangler r2 bucket lifecycle add layer-flow-prototypes expire-sha-index sha256/ --expire-days 31
npx wrangler r2 bucket lifecycle add layer-flow-prototypes expire-tombstones revoked/ --expire-days 90
```

Edit `wrangler.jsonc`: fill `PUBLIC_BASE_URL`, `APPLE_TEAM_ID`, `APP_BUNDLE_ID`, `APP_STORE_ID`
(and `APP_CLIP_BUNDLE_ID` if needed), and uncomment the `routes` custom-domain entry with your
hostname. A Workers **Custom Domain** creates the DNS record + certificate itself (zone must be on
the same account). That is a DNS change: approve it explicitly.

### Secrets (never committed, never in `wrangler.jsonc`)
```sh
openssl rand -base64 48 | tr -d '=+/\n'; echo   # generate locally: ≥32 chars, no whitespace, not starting with dt_
npx wrangler secret put UPLOAD_TOKEN             # prompts; nothing stored in the repo
npx wrangler secret put ADMIN_TOKEN              # optional; must differ from UPLOAD_TOKEN
```
Until `UPLOAD_TOKEN` is set, POST returns 503 (fail closed); reads keep working.

**Rotation:** `wrangler secret put UPLOAD_TOKEN_PREVIOUS` (old value), `wrangler secret put UPLOAD_TOKEN`
(new value), ship the app build with the new token, then `wrangler secret delete UPLOAD_TOKEN_PREVIOUS`
once old builds no longer matter. For a leaked token, replace `UPLOAD_TOKEN` and don't set `_PREVIOUS`.

## 3. Deploy and verify
```sh
npm run check            # typecheck + tests + dry-run bundle
npx wrangler deploy      # production: only with approval
BASE=https://layer-flow-backend.angkahshin.workers.dev UPLOAD_TOKEN="$(cat ~/.layer-secrets/upload-token)" scripts/smoke.sh
curl -sI https://<domain>/.well-known/apple-app-site-association   # 200, application/json, no 3xx
```
Apple fetches AASA through its CDN; after deploy check `https://app-site-association.cdn-apple.com/a/v1/<domain>`.

## 4. LayerClip / Layer app checklist

**Layer app (iPad/iPhone, publisher)**
- [ ] Base URL `https://<domain>`; `POST /v1/prototypes` with `Authorization: Bearer <UPLOAD_TOKEN>`, `Content-Type: application/octet-stream`, `Content-Encoding: gzip`, `X-Layer-Client-Version`.
- [ ] Keep the upload token out of source control: inject from an untracked `.xcconfig`/CI secret at build time. Treat it as extractable (README → Tradeoffs); App Attest is the planned hardening.
- [ ] Handle 401 (bad/rotated token → ask user to update app), 413 (bundle > 5 MiB), 422 (schemaVersion), 429 (honour `Retry-After`), 503 (uploads disabled).
- [ ] Save each share's `deleteToken` in the Keychain; "Stop sharing" = `DELETE /v1/prototypes/:id` with `Authorization: Bearer <deleteToken>`. Never send the upload token there.
- [ ] Show `expiresAt` (30 days) to the user.

**LayerClip (App Clip, viewer)**
- [ ] Associated Domains on app and clip targets: `appclips:<domain>`, `applinks:<domain>`.
- [ ] Parse `https://<domain>/p/<id>` (12 base62 chars) and `GET /v1/prototypes/<id>` with **no auth**. Do not embed the upload token in the clip. URLSession decompresses gzip automatically.
- [ ] Note: Cloudflare's edge serves the stored gzip only to clients sending `Accept-Encoding: gzip` (URLSession does by default); others get plain JSON with a weak `W/` ETag. Both work with `If-None-Match`.
- [ ] Use `ETag`/`If-None-Match`; handle 404 ("expired or not found") and 410 ("removed by publisher").
- [ ] Handle `schemaVersion` ≠ 1 gracefully (prompt to update).

**App Store Connect**
- [ ] Default App Clip Experience URL: `https://<domain>/p` (served as a landing page).
- [ ] Optional Advanced App Clip Experience for prefix `https://<domain>/p/`.
- [ ] Before DNS exists: iOS Settings → Developer → Local Experiences → register `https://<domain>/p/` with the clip bundle ID.
