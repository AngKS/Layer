import { describe, expect, it } from "vitest";
import { env } from "cloudflare:workers";
import { BASE, ADMIN_TOKEN, bundle, call, createOne, freshIp, gunzipText, gzipBytes, upload } from "./helpers";
import { newDeleteToken, newPrototypeId, randomBase62, sha256Hex } from "../src/ids";

const DAY_MS = 86_400_000;

describe("AASA", () => {
  it("serves the exact spec shape with required headers", async () => {
    const res = await call("/.well-known/apple-app-site-association");
    expect(res.status).toBe(200);
    expect(res.headers.get("Content-Type")).toBe("application/json");
    expect(res.headers.get("Cache-Control")).toBe("public, max-age=3600");
    expect(await res.json()).toEqual({
      appclips: { apps: ["TESTTEAM01.com.example.layer.test.Clip"] },
      applinks: { details: [{ appIDs: ["TESTTEAM01.com.example.layer.test"], components: [{ "/": "/p/*", comment: "Open shared Flow Engine prototype" }] }] },
    });
  });
  it("honours APP_CLIP_BUNDLE_ID override", async () => {
    const res = await call("/.well-known/apple-app-site-association", {}, { APP_CLIP_BUNDLE_ID: "com.example.other.Clip" });
    expect((await res.json<any>()).appclips.apps).toEqual(["TESTTEAM01.com.example.other.Clip"]);
  });
  it("returns 503 rather than placeholders when unconfigured", async () => {
    for (const o of [{ APPLE_TEAM_ID: "" }, { APP_BUNDLE_ID: "" }, { APPLE_TEAM_ID: "<APPLE_TEAM_ID>" }, { APPLE_TEAM_ID: "REPLACE_ME" }]) {
      expect((await call("/.well-known/apple-app-site-association", {}, o)).status).toBe(503);
    }
  });
  it("rejects non-GET", async () => {
    expect((await call("/.well-known/apple-app-site-association", { method: "POST" })).status).toBe(405);
  });
});

describe("POST /v1/prototypes", () => {
  it("creates a prototype with unguessable id, delete token, expiry and metadata", async () => {
    const gz = await gzipBytes(JSON.stringify(bundle()));
    const before = Date.now();
    const res = await upload(gz);
    expect(res.status).toBe(201);
    expect(res.headers.get("Cache-Control")).toBe("no-store");
    const body = await res.json<any>();
    expect(Object.keys(body).sort()).toEqual(["deleteToken", "expiresAt", "id", "url"]);
    expect(body.id).toMatch(/^[0-9A-Za-z]{12}$/);
    expect(body.url).toBe(`${BASE}/p/${body.id}`);
    expect(body.deleteToken).toMatch(/^dt_[0-9A-Za-z]{32}$/);
    const exp = Date.parse(body.expiresAt);
    expect(exp - before).toBeGreaterThanOrEqual(30 * DAY_MS - 5000);
    expect(exp - before).toBeLessThanOrEqual(30 * DAY_MS + 5000);
    expect(res.headers.get("Location")).toBe(`${BASE}/v1/prototypes/${body.id}`);

    const obj = await env.PROTOTYPES.head(`p/${body.id}`);
    const m = obj!.customMetadata!;
    expect(m.sha256).toBe(await sha256Hex(gz));
    expect(Date.parse(m.createdAt!)).toBeGreaterThanOrEqual(before - 1000);
    expect(m.expiresAt).toBe(body.expiresAt);
    expect(m.deleteTokenHash).toBe(await sha256Hex(body.deleteToken));
    expect(JSON.stringify(m)).not.toContain(body.deleteToken); // only hash stored
    expect(m.clientVersion).toBe("1.0 (42)");
    expect(await env.PROTOTYPES.head(`sha256/${m.sha256}/${body.id}`)).not.toBeNull();
  });

  it("accepts plain JSON and stores it gzipped", async () => {
    const res = await upload(JSON.stringify(bundle()), { contentType: "application/json; charset=utf-8" });
    expect(res.status).toBe(201);
    const { id } = await res.json<any>();
    const obj = await env.PROTOTYPES.get(`p/${id}`);
    const bytes = new Uint8Array(await obj!.arrayBuffer());
    expect([bytes[0], bytes[1]]).toEqual([0x1f, 0x8b]);
    expect(JSON.parse(await gunzipText(bytes))).toEqual(bundle());
  });

  it.each([
    ["empty body", () => new Uint8Array(), 400, "empty_body"],
    ["corrupt gzip", async () => { const g = await gzipBytes("{\"schemaVersion\":1}"); return g.slice(0, 8); }, 400, "invalid_gzip"],
    ["gzip of non-JSON", () => gzipBytes("not json"), 400, "invalid_json"],
    ["plain non-JSON", () => new TextEncoder().encode("hello"), 400, "invalid_json"],
    ["array", () => gzipBytes("[1]"), 400, "invalid_bundle"],
    ["missing schemaVersion", () => gzipBytes("{\"title\":\"x\"}"), 400, "missing_schema_version"],
    ["string schemaVersion", () => gzipBytes("{\"schemaVersion\":\"1\"}"), 400, "missing_schema_version"],
    ["fractional schemaVersion", () => gzipBytes("{\"schemaVersion\":1.5}"), 400, "missing_schema_version"],
    ["schemaVersion 2", () => gzipBytes("{\"schemaVersion\":2}"), 422, "unsupported_schema_version"],
  ])("rejects %s", async (_l, make, status, code) => {
    const res = await upload(await make());
    expect(res.status).toBe(status);
    expect((await res.json<any>()).error).toBe(code);
  });

  it("rejects unsupported content types", async () => {
    const res = await upload(await gzipBytes(JSON.stringify(bundle())), { contentType: "text/plain" });
    expect(res.status).toBe(415);
  });

  it("enforces the 5 MB compressed cap (streamed, no Content-Length)", async () => {
    const big = crypto.getRandomValues(new Uint8Array(65536));
    const chunks = 5 * 16 + 1; // 5 MB + 64 KB
    const stream = new ReadableStream<Uint8Array>({
      pull(c) { (this as any).n = ((this as any).n ?? 0) + 1; (this as any).n > chunks ? c.close() : c.enqueue(big); },
    });
    const res = await upload(stream as any, {}, {});
    expect(res.status).toBe(413);
    expect((await res.json<any>()).error).toBe("payload_too_large");
  });

  it("accepts a bundle just under 5 MB compressed", async () => {
    // Random base64 "asset" barely compresses, approximating real WebP/JPEG payloads.
    const rnd = new Uint8Array(5_150_000);
    for (let i = 0; i < rnd.length; i += 65536) crypto.getRandomValues(rnd.subarray(i, i + 65536));
    let bin = ""; for (const b of rnd) bin += String.fromCharCode(b);
    const gz = await gzipBytes(JSON.stringify(bundle({ assets: [{ id: "a", data: btoa(bin) }] })));
    expect(gz.byteLength).toBeLessThan(5 * 1024 * 1024);
    expect(gz.byteLength).toBeGreaterThan(4 * 1024 * 1024);
    expect((await upload(gz)).status).toBe(201);
  });

  it("rejects decompression bombs", async () => {
    const gz = await gzipBytes(`{"schemaVersion":1,"pad":"${"a".repeat(2_000_000)}"}`);
    const res = await upload(gz, {}, { MAX_DECOMPRESSED_BYTES: "1000000" });
    expect(res.status).toBe(413);
    expect((await res.json<any>()).error).toBe("decompressed_too_large");
  });

  it("rate-limits uploads per IP (sliding hour) with Retry-After", async () => {
    const ip = freshIp();
    const gz = await gzipBytes(JSON.stringify(bundle()));
    for (let i = 0; i < 3; i++) expect((await upload(gz, { ip }, { POST_LIMIT_PER_HOUR: "3" })).status).toBe(201);
    const limited = await upload(gz, { ip }, { POST_LIMIT_PER_HOUR: "3" });
    expect(limited.status).toBe(429);
    expect(Number(limited.headers.get("Retry-After"))).toBeGreaterThan(0);
    expect((await upload(gz, { ip: freshIp() }, { POST_LIMIT_PER_HOUR: "3" })).status).toBe(201);
  });

  it("groups IPv6 clients by /64", async () => {
    const gz = await gzipBytes(JSON.stringify(bundle()));
    const o = { POST_LIMIT_PER_HOUR: "1" };
    expect((await upload(gz, { ip: "2001:db8:aaaa:1::1" }, o)).status).toBe(201);
    expect((await upload(gz, { ip: "2001:db8:aaaa:1:ffff::2" }, o)).status).toBe(429);
  });
});

describe("GET /v1/prototypes/:id", () => {
  it("serves the stored gzip with cache headers and sha256 ETag", async () => {
    const gz = await gzipBytes(JSON.stringify(bundle()));
    const { id } = await (await upload(gz)).json<any>();
    const res = await call(`/v1/prototypes/${id}`);
    expect(res.status).toBe(200);
    expect(res.headers.get("Content-Type")).toBe("application/json");
    expect(res.headers.get("Content-Encoding")).toBe("gzip");
    expect(res.headers.get("Cache-Control")).toMatch(/^public, max-age=86400, immutable$/);
    expect(res.headers.get("ETag")).toBe(`"${await sha256Hex(gz)}"`);
    const raw = new Uint8Array(await res.arrayBuffer());
    expect(raw).toEqual(gz); // exact bytes, not re-encoded
    expect(JSON.parse(await gunzipText(raw))).toEqual(bundle());
  });

  it("returns 304 for matching If-None-Match", async () => {
    const { id } = await createOne();
    const etag = (await call(`/v1/prototypes/${id}`)).headers.get("ETag")!;
    const res = await call(`/v1/prototypes/${id}`, { headers: { "If-None-Match": `W/${etag}, "other"` } });
    expect(res.status).toBe(304);
    expect(res.headers.get("ETag")).toBe(etag);
  });

  it("supports HEAD", async () => {
    const { id } = await createOne();
    const res = await call(`/v1/prototypes/${id}`, { method: "HEAD" });
    expect(res.status).toBe(200);
    expect(res.body).toBeNull();
  });

  it("404s unknown and malformed ids", async () => {
    expect((await call(`/v1/prototypes/${newPrototypeId()}`)).status).toBe(404);
    expect((await call(`/v1/prototypes/short`)).status).toBe(404);
    expect((await call(`/v1/prototypes/..%2Fsecret00`)).status).toBe(404);
  });

  it("404s expired prototypes and caps max-age near expiry", async () => {
    const { id } = await createOne();
    const key = `p/${id}`;
    const obj = await env.PROTOTYPES.get(key);
    const bytes = await obj!.arrayBuffer();
    const put = (expiresAt: string) =>
      env.PROTOTYPES.put(key, bytes, { httpMetadata: obj!.httpMetadata, customMetadata: { ...obj!.customMetadata, expiresAt } });

    await put(new Date(Date.now() + 120_000).toISOString());
    const near = await call(`/v1/prototypes/${id}`);
    const maxAge = Number(/max-age=(\d+)/.exec(near.headers.get("Cache-Control")!)![1]);
    expect(maxAge).toBeLessThanOrEqual(120);

    await put(new Date(Date.now() - 1000).toISOString());
    expect((await call(`/v1/prototypes/${id}`)).status).toBe(404);
    expect((await call(`/p/${id}`)).status).toBe(404);
    expect(await env.PROTOTYPES.head(key)).toBeNull(); // eagerly cleaned up
  });
});

describe("DELETE /v1/prototypes/:id", () => {
  it("requires the matching delete token, then revokes (410)", async () => {
    const { id, deleteToken } = await createOne();
    const del = (auth?: string) => call(`/v1/prototypes/${id}`, { method: "DELETE", headers: auth ? { Authorization: auth } : {} });

    expect((await del()).status).toBe(401);
    expect((await del(`Bearer ${newDeleteToken()}`)).status).toBe(403);
    expect((await del(`Bearer ${deleteToken}`)).status).toBe(204);

    const get = await call(`/v1/prototypes/${id}`);
    expect(get.status).toBe(410);
    expect((await get.json<any>()).error).toBe("revoked");
    expect((await call(`/p/${id}`)).status).toBe(410);
    expect((await del(`Bearer ${deleteToken}`)).status).toBe(410);

    const tomb = await env.PROTOTYPES.get(`revoked/${id}`);
    const t = await tomb!.json<any>();
    expect(t).toMatchObject({ id, reason: "publisher" });
    expect(t.sha256).toMatch(/^[0-9a-f]{64}$/);
  });

  it("delete token of one prototype cannot delete another", async () => {
    const a = await createOne();
    const b = await createOne();
    const res = await call(`/v1/prototypes/${b.id}`, { method: "DELETE", headers: { Authorization: `Bearer ${a.deleteToken}` } });
    expect(res.status).toBe(403);
  });
});

describe("/p/:id share page", () => {
  it("renders OG tags, App Clip meta and non-iOS message; escapes title", async () => {
    const { id } = await createOne({ title: `<script>alert("x")</script> & Co` });
    const res = await call(`/p/${id}`);
    expect(res.status).toBe(200);
    expect(res.headers.get("Content-Type")).toBe("text/html; charset=utf-8");
    expect(res.headers.get("Content-Security-Policy")).toMatch(/default-src 'none'; .*script-src 'sha256-/);
    const html = await res.text();
    expect(html).toContain(`<meta name="apple-itunes-app" content="app-id=0000000000, app-clip-bundle-id=com.example.layer.test.Clip, app-clip-display=card">`);
    expect(html).toContain(`<meta property="og:title" content="&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; Co">`);
    expect(html).toContain(`<meta property="og:description"`);
    expect(html).toMatch(/iPhone or iPad/);
    expect(html).not.toContain(`<script>alert`);
  });

  it("omits the apple-itunes-app tag until APP_STORE_ID is set", async () => {
    const html = await (await call("/p", {}, { APP_STORE_ID: "" })).text();
    expect(html).not.toContain("apple-itunes-app");
  });

  it("serves a landing page at /p (default App Clip experience URL)", async () => {
    for (const p of ["/p", "/p/"]) {
      const res = await call(p);
      expect(res.status).toBe(200);
      expect(await res.text()).toContain("apple-itunes-app");
    }
  });

  it("404s unknown ids", async () => {
    expect((await call(`/p/${newPrototypeId()}`)).status).toBe(404);
  });
});

describe("admin moderation", () => {
  const auth = { Authorization: `Bearer ${ADMIN_TOKEN}` };
  it("is hidden without ADMIN_TOKEN", async () => {
    const { id } = await createOne();
    expect((await call(`/v1/admin/prototypes/${id}`, { headers: auth }, { ADMIN_TOKEN: "" })).status).toBe(404);
  });
  it("shows metadata (without token hash) and purges all copies by sha256", async () => {
    const unique = { title: `dup-${crypto.randomUUID()}` };
    const a = await createOne(unique);
    const b = await createOne(unique);
    const info = await (await call(`/v1/admin/prototypes/${a.id}`, { headers: auth })).json<any>();
    expect(info.state).toBe("active");
    expect(info.deleteTokenHash).toBeUndefined();
    const res = await call(`/v1/admin/sha256/${info.sha256}/revoke`, { method: "POST", headers: auth });
    expect((await res.json<any>()).revoked.sort()).toEqual([a.id, b.id].sort());
    expect((await call(`/v1/prototypes/${a.id}`)).status).toBe(410);
    expect((await call(`/v1/prototypes/${b.id}`)).status).toBe(410);
  });
});

describe("ids", () => {
  it("are 12-char base62, unique, and roughly uniform", () => {
    const seen = new Set<string>();
    const counts = new Map<string, number>();
    for (let i = 0; i < 20000; i++) {
      const id = newPrototypeId();
      expect(id).toMatch(/^[0-9A-Za-z]{12}$/);
      seen.add(id);
      for (const ch of id) counts.set(ch, (counts.get(ch) ?? 0) + 1);
    }
    expect(seen.size).toBe(20000);
    expect(counts.size).toBe(62);
    const expected = (20000 * 12) / 62;
    for (const c of counts.values()) expect(Math.abs(c - expected) / expected).toBeLessThan(0.1);
    expect(randomBase62(40)).toHaveLength(40);
  });
});

describe("misc", () => {
  it("unknown routes 404 and wrong methods 405", async () => {
    expect((await call("/nope")).status).toBe(404);
    expect((await call("/v1/prototypes")).status).toBe(405);
    expect((await call(`/v1/prototypes/${newPrototypeId()}`, { method: "PUT" })).status).toBe(405);
  });
});
