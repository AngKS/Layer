import { loadConfig, type Config } from "./config";
import { HttpError, readCapped, validateBundle } from "./payload";
import { DELETE_TOKEN_PREFIX, ID_RE, newDeleteToken, newPrototypeId, safeEqual, sha256Hex } from "./ids";
import { prototypePage, PAGE_SCRIPT } from "./html";
import { clientKey, UploadRateLimiter } from "./ratelimit";

export { UploadRateLimiter };

const DAY = 86_400;
const objKey = (id: string) => `p/${id}`;
const tombKey = (id: string) => `revoked/${id}`;
const shaKey = (sha: string, id: string) => `sha256/${sha}/${id}`;

interface ProtoMeta {
  sha256: string;
  createdAt: string;
  expiresAt: string;
  deleteTokenHash: string;
  schemaVersion: string;
  sizeBytes: string;
  title?: string; // URI-encoded
  clientVersion?: string;
}

const BASE_HEADERS = {
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
};

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...BASE_HEADERS, ...headers },
  });
}

const errorResponse = (status: number, code: string, message: string, headers: Record<string, string> = {}) =>
  json(status, { error: code, message }, headers);

let scriptHash: Promise<string> | undefined;
async function html(status: number, body: string, cacheControl: string): Promise<Response> {
  scriptHash ??= crypto.subtle
    .digest("SHA-256", new TextEncoder().encode(PAGE_SCRIPT))
    .then((d) => btoa(String.fromCharCode(...new Uint8Array(d))));
  const csp = `default-src 'none'; style-src 'unsafe-inline'; script-src 'sha256-${await scriptHash}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`;
  return new Response(body, {
    status,
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": cacheControl, "Content-Security-Policy": csp, ...BASE_HEADERS },
  });
}

const baseUrl = (cfg: Config, req: Request) => cfg.publicBaseUrl ?? new URL(req.url).origin;
const isExpired = (m: Partial<ProtoMeta>, now = Date.now()) => !m.expiresAt || Date.parse(m.expiresAt) <= now;

async function readLimit(env: Env, req: Request): Promise<Response | null> {
  if (!env.READ_LIMITER) return null;
  try {
    const { success } = await env.READ_LIMITER.limit({ key: clientKey(req) });
    return success ? null : errorResponse(429, "rate_limited", "Too many requests", { "Retry-After": "60" });
  } catch {
    return null; // fail open: limiter outages must not take reads down
  }
}

function bearer(req: Request): string | null {
  const m = /^Bearer\s+(\S+)\s*$/i.exec(req.headers.get("Authorization") ?? "");
  return m ? m[1]! : null;
}

/** Compares against every candidate (no early exit) so timing doesn't reveal which matched. */
async function matchesAny(given: string, candidates: string[]): Promise<boolean> {
  const results = await Promise.all(candidates.map((c) => safeEqual(given, c)));
  return results.includes(true);
}

// ---------------------------------------------------------------- AASA

function aasa(cfg: Config): Response {
  if (!cfg.appleTeamId || !cfg.appBundleId || !cfg.appClipBundleId) {
    return errorResponse(503, "not_configured", "APPLE_TEAM_ID and APP_BUNDLE_ID must be configured");
  }
  const body = {
    appclips: { apps: [`${cfg.appleTeamId}.${cfg.appClipBundleId}`] },
    applinks: {
      details: [
        {
          appIDs: [`${cfg.appleTeamId}.${cfg.appBundleId}`],
          components: [{ "/": "/p/*", comment: "Open shared Flow Engine prototype" }],
        },
      ],
    },
  };
  return new Response(JSON.stringify(body), {
    headers: { "Content-Type": "application/json", "Cache-Control": "public, max-age=3600", ...BASE_HEADERS },
  });
}

// ---------------------------------------------------------------- POST

const ACCEPTED_TYPES = ["application/octet-stream", "application/json", "application/gzip"];

async function createPrototype(req: Request, env: Env, cfg: Config): Promise<Response> {
  // Auth before rate limiting / body reads, so anonymous callers cost nothing.
  if (!cfg.uploadToken) {
    return errorResponse(503, "uploads_not_configured", "Uploads are disabled: UPLOAD_TOKEN secret is not configured");
  }
  const given = bearer(req);
  if (!given || given.startsWith(DELETE_TOKEN_PREFIX) || !(await matchesAny(given, [cfg.uploadToken, ...cfg.uploadTokensPrevious]))) {
    // Never echo or log the presented token.
    return errorResponse(401, "unauthorized", "Authorization: Bearer <upload token> required", {
      "WWW-Authenticate": 'Bearer realm="layer-upload"',
    });
  }

  const ns = env.UPLOAD_LIMITER as DurableObjectNamespace<UploadRateLimiter>;
  const limiter = ns.get(ns.idFromName(clientKey(req)));
  const rl = await limiter.consume(cfg.postLimitPerHour, 3600);
  if (!rl.allowed) {
    return errorResponse(429, "rate_limited", `Upload limit is ${cfg.postLimitPerHour} per hour`, { "Retry-After": String(rl.retryAfter) });
  }

  const type = (req.headers.get("Content-Type") ?? "").split(";")[0]!.trim().toLowerCase();
  if (!ACCEPTED_TYPES.includes(type)) {
    throw new HttpError(415, "unsupported_media_type", "Content-Type must be application/octet-stream or application/json");
  }
  const declared = Number(req.headers.get("Content-Length") ?? "NaN");
  if (Number.isFinite(declared) && declared > cfg.maxUploadBytes) {
    throw new HttpError(413, "payload_too_large", `Body exceeds ${cfg.maxUploadBytes} bytes`);
  }
  const raw = await readCapped(req.body, cfg.maxUploadBytes, "payload_too_large", "Body");
  const bundle = await validateBundle(raw, cfg.maxDecompressedBytes);
  if (bundle.stored.byteLength > cfg.maxUploadBytes) {
    throw new HttpError(413, "payload_too_large", `Compressed bundle exceeds ${cfg.maxUploadBytes} bytes`);
  }

  const sha = await sha256Hex(bundle.stored);
  const deleteToken = newDeleteToken();
  const now = new Date();
  const expiresAt = new Date(now.getTime() + cfg.expiryDays * DAY * 1000);

  let id = newPrototypeId();
  for (let i = 0; (await env.PROTOTYPES.head(objKey(id))) || (await env.PROTOTYPES.head(tombKey(id))); i++) {
    if (i >= 3) throw new HttpError(503, "id_collision", "Could not allocate an id, retry");
    id = newPrototypeId();
  }

  const clientVersion = (req.headers.get("X-Layer-Client-Version") ?? "").replace(/[^\w.\-+() ]/g, "").slice(0, 64);
  const meta: ProtoMeta = {
    sha256: sha,
    createdAt: now.toISOString(),
    expiresAt: expiresAt.toISOString(),
    deleteTokenHash: await sha256Hex(deleteToken),
    schemaVersion: String(bundle.schemaVersion),
    sizeBytes: String(bundle.stored.byteLength),
    ...(bundle.title ? { title: encodeURIComponent(bundle.title) } : {}),
    ...(clientVersion ? { clientVersion } : {}),
  };
  await env.PROTOTYPES.put(objKey(id), bundle.stored, {
    httpMetadata: { contentType: "application/json", contentEncoding: "gzip" },
    customMetadata: meta as unknown as Record<string, string>,
    sha256: sha,
  });
  // Moderation index: lets an operator find/purge every share of identical content.
  await env.PROTOTYPES.put(shaKey(sha, id), "", { customMetadata: { createdAt: meta.createdAt } });

  const url = `${baseUrl(cfg, req)}/p/${id}`;
  return json(201, { id, url, expiresAt: meta.expiresAt, deleteToken }, {
    Location: `${baseUrl(cfg, req)}/v1/prototypes/${id}`,
    "X-RateLimit-Remaining": String(rl.remaining),
  });
}

// ---------------------------------------------------------------- GET / DELETE

type Lookup =
  | { state: "active"; meta: ProtoMeta }
  | { state: "revoked" }
  | { state: "missing" };

async function missingOrRevoked(env: Env, id: string): Promise<Lookup> {
  return (await env.PROTOTYPES.head(tombKey(id))) ? { state: "revoked" } : { state: "missing" };
}

function expireLater(ctx: ExecutionContext, env: Env, id: string, meta: Partial<ProtoMeta>) {
  ctx.waitUntil(
    env.PROTOTYPES.delete([objKey(id), ...(meta.sha256 ? [shaKey(meta.sha256, id)] : [])]).catch(() => {}),
  );
}

async function lookup(env: Env, ctx: ExecutionContext, id: string): Promise<Lookup> {
  const head = await env.PROTOTYPES.head(objKey(id));
  if (!head) return missingOrRevoked(env, id);
  const meta = head.customMetadata as unknown as ProtoMeta;
  if (isExpired(meta)) {
    expireLater(ctx, env, id, meta);
    return { state: "missing" };
  }
  return { state: "active", meta };
}

function etagMatches(header: string | null, sha: string): boolean {
  if (!header) return false;
  return header.split(",").some((t) => {
    const v = t.trim().replace(/^W\//, "");
    return v === "*" || v === `"${sha}"`;
  });
}

const goneOrMissing = (s: "revoked" | "missing") =>
  s === "revoked"
    ? errorResponse(410, "revoked", "This prototype was removed by its publisher", { "Cache-Control": "public, max-age=300" })
    : errorResponse(404, "not_found", "Prototype not found or expired", { "Cache-Control": "public, max-age=60" });

async function getPrototype(req: Request, env: Env, ctx: ExecutionContext, id: string): Promise<Response> {
  if (!ID_RE.test(id)) return goneOrMissing("missing");
  const obj = await env.PROTOTYPES.get(objKey(id));
  if (!obj) return goneOrMissing((await missingOrRevoked(env, id)).state as "revoked" | "missing");
  const meta = obj.customMetadata as unknown as ProtoMeta;
  if (isExpired(meta)) {
    await obj.body.cancel();
    expireLater(ctx, env, id, meta);
    return goneOrMissing("missing");
  }

  // Never let a cache hold the bundle past its expiry.
  const ttl = Math.max(0, Math.min(DAY, Math.floor((Date.parse(meta.expiresAt) - Date.now()) / 1000)));
  const headers: Record<string, string> = {
    ...BASE_HEADERS,
    "Content-Type": "application/json",
    "Cache-Control": `public, max-age=${ttl}, immutable`,
    ETag: `"${meta.sha256}"`,
    "X-Layer-Expires-At": meta.expiresAt,
    "X-Layer-Created-At": meta.createdAt,
    "X-Layer-Schema-Version": meta.schemaVersion,
  };
  if (etagMatches(req.headers.get("If-None-Match"), meta.sha256)) {
    await obj.body.cancel();
    return new Response(null, { status: 304, headers });
  }
  headers["Content-Encoding"] = "gzip";
  headers["Content-Length"] = String(obj.size);
  if (req.method === "HEAD") {
    await obj.body.cancel();
    return new Response(null, { headers, encodeBody: "manual" });
  }
  // Body is already gzip: "manual" tells the runtime not to re-encode it.
  return new Response(obj.body, { headers, encodeBody: "manual" });
}

async function revoke(env: Env, id: string, meta: ProtoMeta, reason: string): Promise<void> {
  // Tombstone first, so a crash mid-way never turns a revoked share back into a 404→reupload race.
  await env.PROTOTYPES.put(
    tombKey(id),
    JSON.stringify({ id, sha256: meta.sha256, createdAt: meta.createdAt, revokedAt: new Date().toISOString(), reason }),
    { httpMetadata: { contentType: "application/json" }, customMetadata: { sha256: meta.sha256, reason } },
  );
  await env.PROTOTYPES.delete([objKey(id), shaKey(meta.sha256, id)]);
}

async function deletePrototype(req: Request, env: Env, ctx: ExecutionContext, id: string): Promise<Response> {
  const token = bearer(req);
  // Only per-prototype delete tokens (dt_…) are accepted here; the upload token never authorizes deletes.
  if (!token || !token.startsWith(DELETE_TOKEN_PREFIX)) {
    return errorResponse(401, "unauthorized", "Authorization: Bearer <deleteToken> required", {
      "WWW-Authenticate": 'Bearer realm="layer-delete"',
    });
  }
  if (!ID_RE.test(id)) return goneOrMissing("missing");
  const found = await lookup(env, ctx, id);
  if (found.state !== "active") return goneOrMissing(found.state);
  if (!(await safeEqual(await sha256Hex(token), found.meta.deleteTokenHash))) {
    return errorResponse(403, "forbidden", "Invalid delete token");
  }
  await revoke(env, id, found.meta, "publisher");
  return new Response(null, { status: 204, headers: BASE_HEADERS });
}

// ---------------------------------------------------------------- /p/:id

async function sharePage(req: Request, env: Env, ctx: ExecutionContext, cfg: Config, id: string | null): Promise<Response> {
  const url = `${baseUrl(cfg, req)}/p${id ? `/${id}` : ""}`;
  if (!id) return html(200, prototypePage(cfg, { kind: "landing", url }), "public, max-age=3600");
  const found = ID_RE.test(id) ? await lookup(env, ctx, id) : ({ state: "missing" } as const);
  if (found.state === "active") {
    const title = found.meta.title ? decodeURIComponent(found.meta.title) : null;
    return html(200, prototypePage(cfg, { kind: "active", id, title, url }), "public, max-age=300");
  }
  return html(found.state === "revoked" ? 410 : 404, prototypePage(cfg, { kind: found.state === "revoked" ? "revoked" : "not_found" }), "public, max-age=60");
}

// ---------------------------------------------------------------- admin (optional)

async function admin(req: Request, env: Env, ctx: ExecutionContext, cfg: Config, path: string): Promise<Response> {
  if (!cfg.adminToken) return errorResponse(404, "not_found", "Not found");
  const token = bearer(req);
  if (!token || !(await safeEqual(token, cfg.adminToken))) return errorResponse(401, "unauthorized", "Admin token required");

  let m = /^\/v1\/admin\/prototypes\/([0-9A-Za-z]{12})$/.exec(path);
  if (m && req.method === "GET") {
    const id = m[1]!;
    const head = await env.PROTOTYPES.head(objKey(id));
    if (head) {
      const { deleteTokenHash: _omit, ...meta } = head.customMetadata as unknown as ProtoMeta;
      return json(200, { id, state: isExpired(meta) ? "expired" : "active", ...meta });
    }
    const tomb = await env.PROTOTYPES.get(tombKey(id));
    return tomb ? json(200, { state: "revoked", ...(await tomb.json<object>()) }) : errorResponse(404, "not_found", "Not found");
  }
  m = /^\/v1\/admin\/prototypes\/([0-9A-Za-z]{12})\/revoke$/.exec(path);
  if (m && req.method === "POST") {
    const id = m[1]!;
    const head = await env.PROTOTYPES.head(objKey(id));
    if (!head) return goneOrMissing((await missingOrRevoked(env, id)).state as "revoked" | "missing");
    await revoke(env, id, head.customMetadata as unknown as ProtoMeta, "moderation");
    return json(200, { revoked: [id] });
  }
  m = /^\/v1\/admin\/sha256\/([0-9a-f]{64})\/revoke$/.exec(path);
  if (m && req.method === "POST") {
    const sha = m[1]!;
    const revoked: string[] = [];
    let cursor: string | undefined;
    do {
      const page = await env.PROTOTYPES.list({ prefix: `sha256/${sha}/`, cursor });
      for (const o of page.objects) {
        const id = o.key.slice(`sha256/${sha}/`.length);
        const head = await env.PROTOTYPES.head(objKey(id));
        if (head) {
          await revoke(env, id, head.customMetadata as unknown as ProtoMeta, "moderation");
          revoked.push(id);
        } else {
          await env.PROTOTYPES.delete(o.key);
        }
      }
      cursor = page.truncated ? page.cursor : undefined;
    } while (cursor);
    return json(200, { revoked });
  }
  return errorResponse(404, "not_found", "Not found");
}

// ---------------------------------------------------------------- router

const methodNotAllowed = (allow: string) => errorResponse(405, "method_not_allowed", "Method not allowed", { Allow: allow });

async function route(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const cfg = loadConfig(env);
  const { pathname } = new URL(req.url);
  const read = req.method === "GET" || req.method === "HEAD";

  if (pathname === "/.well-known/apple-app-site-association" || pathname === "/apple-app-site-association") {
    return read ? aasa(cfg) : methodNotAllowed("GET, HEAD");
  }
  if (pathname === "/healthz") return json(200, { ok: true });

  if (pathname === "/v1/prototypes") {
    return req.method === "POST" ? createPrototype(req, env, cfg) : methodNotAllowed("POST");
  }
  let m = /^\/v1\/prototypes\/([^/]+)$/.exec(pathname);
  if (m) {
    if (!read && req.method !== "DELETE") return methodNotAllowed("GET, HEAD, DELETE");
    const limited = await readLimit(env, req);
    if (limited) return limited;
    return read ? getPrototype(req, env, ctx, m[1]!) : deletePrototype(req, env, ctx, m[1]!);
  }
  m = /^\/p(?:\/([^/]*))?\/?$/.exec(pathname);
  if (m) {
    if (!read) return methodNotAllowed("GET, HEAD");
    const limited = await readLimit(env, req);
    if (limited) return limited;
    return sharePage(req, env, ctx, cfg, m[1] || null);
  }
  if (pathname.startsWith("/v1/admin/")) return admin(req, env, ctx, cfg, pathname);
  return errorResponse(404, "not_found", "Not found");
}

export default {
  async fetch(req, env, ctx): Promise<Response> {
    try {
      const res = await route(req, env, ctx);
      // HEAD: drop bodies the handlers produced for GET (runtime keeps headers).
      return req.method === "HEAD" && res.body ? new Response(null, res) : res;
    } catch (e) {
      if (e instanceof HttpError) return errorResponse(e.status, e.code, e.message, e.headers);
      console.error("unhandled", e);
      return errorResponse(500, "internal_error", "Internal error");
    }
  },
} satisfies ExportedHandler<Env>;
