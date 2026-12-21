import { env } from "cloudflare:workers";
import { createExecutionContext, waitOnExecutionContext } from "cloudflare:test";
import worker from "../src/index";

export const UPLOAD_TOKEN = "ut_test_upload_token_fixture_0123456789";
export const ADMIN_TOKEN = "admin_test_token_fixture_0123456789abc";
export const BASE = "https://layer.test";

export async function gzipBytes(data: string | Uint8Array): Promise<Uint8Array> {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  const s = new Blob([bytes]).stream().pipeThrough(new CompressionStream("gzip"));
  return new Uint8Array(await new Response(s).arrayBuffer());
}
export async function gunzipText(bytes: ArrayBuffer | Uint8Array): Promise<string> {
  const s = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
  return new Response(s).text();
}

export const bundle = (extra: Record<string, unknown> = {}) => ({
  schemaVersion: 1,
  title: "Checkout flow",
  startScreenID: "s1",
  tokens: {},
  components: [],
  screens: [{ id: "s1" }],
  assets: [],
  ...extra,
});

let ipCounter = 0;
/** Unique client IP per call site so rate-limit state never leaks between tests. */
export const freshIp = () => `2001:db8:${(ipCounter++).toString(16)}::1`;

/** Calls the Worker in-process with optional env overrides. */
export async function call(
  path: string,
  init: RequestInit & { ip?: string } = {},
  envOverrides: Partial<Record<keyof Env, unknown>> = {},
): Promise<Response> {
  const headers = new Headers(init.headers);
  if (!headers.has("CF-Connecting-IP")) headers.set("CF-Connecting-IP", init.ip ?? "198.51.100.7");
  const req = new Request(`${BASE}${path}`, { ...init, headers });
  const ctx = createExecutionContext();
  const res = await worker.fetch(req as Request<unknown, IncomingRequestCfProperties>, { ...env, ...envOverrides } as Env, ctx);
  await waitOnExecutionContext(ctx);
  return res;
}

export async function upload(
  body: BodyInit | null,
  opts: { token?: string | null; ip?: string; contentType?: string; headers?: Record<string, string> } = {},
  envOverrides: Partial<Record<keyof Env, unknown>> = {},
): Promise<Response> {
  const headers: Record<string, string> = {
    "Content-Type": opts.contentType ?? "application/octet-stream",
    "X-Layer-Client-Version": "1.0 (42)",
    ...opts.headers,
  };
  const token = opts.token === undefined ? UPLOAD_TOKEN : opts.token;
  if (token !== null) headers.Authorization = `Bearer ${token}`;
  return call("/v1/prototypes", { method: "POST", body, headers, ip: opts.ip ?? freshIp() }, envOverrides);
}

export interface Created { id: string; url: string; expiresAt: string; deleteToken: string }
export async function createOne(extra: Record<string, unknown> = {}): Promise<Created> {
  const res = await upload(await gzipBytes(JSON.stringify(bundle(extra))));
  if (res.status !== 201) throw new Error(`upload failed ${res.status}: ${await res.text()}`);
  return res.json();
}
