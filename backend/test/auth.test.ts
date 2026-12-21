import { describe, expect, it } from "vitest";
import { env } from "cloudflare:workers";
import { bundle, call, createOne, gzipBytes, upload, UPLOAD_TOKEN, ADMIN_TOKEN } from "./helpers";

const gz = () => gzipBytes(JSON.stringify(bundle()));

describe("upload bearer auth (POST /v1/prototypes)", () => {
  it("accepts the configured upload token", async () => {
    expect((await upload(await gz())).status).toBe(201);
  });

  it.each([
    ["missing Authorization", null],
    ["wrong token", "ut_wrong_token_but_long_enough_000000000"],
    ["token with one char changed", UPLOAD_TOKEN.slice(0, -1) + "X"],
    ["token prefix only", UPLOAD_TOKEN.slice(0, 20)],
    ["token plus suffix", UPLOAD_TOKEN + "x"],
  ])("rejects %s with 401 + WWW-Authenticate", async (_label, token) => {
    const res = await upload(await gz(), { token });
    expect(res.status).toBe(401);
    expect(res.headers.get("WWW-Authenticate")).toMatch(/^Bearer\b/);
    const text = await res.text();
    expect(text).toContain("unauthorized");
    if (token) expect(text).not.toContain(token); // never echoed
  });

  it("rejects other auth schemes and legacy headers", async () => {
    const variants: Record<string, string>[] = [
      { Authorization: `Basic ${btoa(`x:${UPLOAD_TOKEN}`)}` },
      { Authorization: UPLOAD_TOKEN },
      { "X-Layer-Upload-Key": UPLOAD_TOKEN },
    ];
    for (const headers of variants) {
      const res = await upload(await gz(), { token: null, headers });
      expect(res.status).toBe(401);
      expect(res.headers.get("WWW-Authenticate")).toMatch(/^Bearer\b/);
    }
  });

  it("accepts case-insensitive 'bearer' scheme", async () => {
    const res = await upload(await gz(), { token: null, headers: { Authorization: `bearer ${UPLOAD_TOKEN}` } });
    expect(res.status).toBe(201);
  });

  it("a delete token can never authorize an upload", async () => {
    const created = await createOne();
    const res = await upload(await gz(), { token: created.deleteToken });
    expect(res.status).toBe(401);
  });

  it("fails closed (503) when UPLOAD_TOKEN is unset, short, or dt_-prefixed", async () => {
    for (const UPLOAD_TOKEN_OVERRIDE of [undefined, "", "too-short", "dt_" + "a".repeat(40), "contains whitespace inside the token value 12345"]) {
      const res = await upload(await gz(), { token: UPLOAD_TOKEN_OVERRIDE ?? "anything" }, { UPLOAD_TOKEN: UPLOAD_TOKEN_OVERRIDE });
      expect(res.status, String(UPLOAD_TOKEN_OVERRIDE)).toBe(503);
      expect((await res.json<{ error: string }>()).error).toBe("uploads_not_configured");
    }
  });

  it("accepts UPLOAD_TOKEN_PREVIOUS during rotation, only alongside a valid primary", async () => {
    const prev = "ut_previous_rotation_token_fixture_00000";
    expect((await upload(await gz(), { token: prev }, { UPLOAD_TOKEN_PREVIOUS: prev })).status).toBe(201);
    expect((await upload(await gz(), { token: UPLOAD_TOKEN }, { UPLOAD_TOKEN_PREVIOUS: prev })).status).toBe(201);
    expect((await upload(await gz(), { token: prev })).status).toBe(401); // not configured => rejected
    expect((await upload(await gz(), { token: prev }, { UPLOAD_TOKEN: "", UPLOAD_TOKEN_PREVIOUS: prev })).status).toBe(503);
  });

  it("checks auth before reading the body or consuming rate-limit quota", async () => {
    const ip = "192.0.2.77";
    for (let i = 0; i < 5; i++) {
      expect((await upload(new Uint8Array(10), { token: null, ip }, { POST_LIMIT_PER_HOUR: "2" })).status).toBe(401);
    }
    // Quota untouched by the failed attempts.
    expect((await upload(await gz(), { ip }, { POST_LIMIT_PER_HOUR: "2" })).status).toBe(201);
  });
});

describe("delete token scheme is separate", () => {
  it("the upload token cannot delete a prototype", async () => {
    const { id } = await createOne();
    const res = await call(`/v1/prototypes/${id}`, { method: "DELETE", headers: { Authorization: `Bearer ${UPLOAD_TOKEN}` } });
    expect(res.status).toBe(401);
    expect(res.headers.get("WWW-Authenticate")).toMatch(/^Bearer\b/);
    expect((await call(`/v1/prototypes/${id}`)).status).toBe(200);
  });

  it("the admin token cannot delete via the publisher endpoint", async () => {
    const { id } = await createOne();
    const res = await call(`/v1/prototypes/${id}`, { method: "DELETE", headers: { Authorization: `Bearer ${ADMIN_TOKEN}` } });
    expect(res.status).toBe(401);
  });

  it("the upload token does not unlock admin endpoints", async () => {
    const { id } = await createOne();
    const res = await call(`/v1/admin/prototypes/${id}`, { headers: { Authorization: `Bearer ${UPLOAD_TOKEN}` } });
    expect(res.status).toBe(401);
  });

  it("admin is disabled if ADMIN_TOKEN equals UPLOAD_TOKEN", async () => {
    const { id } = await createOne();
    const res = await call(`/v1/admin/prototypes/${id}`, { headers: { Authorization: `Bearer ${UPLOAD_TOKEN}` } }, { ADMIN_TOKEN: UPLOAD_TOKEN });
    expect(res.status).toBe(404);
  });
});

describe("public endpoints need no auth", () => {
  it("AASA, /p/:id and GET /v1/prototypes/:id are public", async () => {
    const { id } = await createOne();
    for (const path of ["/.well-known/apple-app-site-association", `/p/${id}`, `/v1/prototypes/${id}`, "/p"]) {
      const res = await call(path);
      expect(res.status, path).toBe(200);
    }
  });

  it("secrets are not exposed in env-derived responses", async () => {
    const res = await call("/.well-known/apple-app-site-association");
    const text = await res.text();
    expect(text).not.toContain(env.UPLOAD_TOKEN!);
  });
});
