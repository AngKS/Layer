export class HttpError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
    public headers: Record<string, string> = {},
  ) {
    super(message);
  }
}

/** Read a stream fully, failing with 413 as soon as `limit` bytes are exceeded. */
export async function readCapped(
  stream: ReadableStream<Uint8Array> | null,
  limit: number,
  code: string,
  what: string,
): Promise<Uint8Array> {
  if (!stream) return new Uint8Array();
  const reader = stream.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > limit) {
      await reader.cancel().catch(() => {});
      throw new HttpError(413, code, `${what} exceeds ${limit} bytes`);
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.byteLength;
  }
  return out;
}

export const isGzip = (b: Uint8Array) => b.length >= 2 && b[0] === 0x1f && b[1] === 0x8b;

async function gunzip(bytes: Uint8Array, limit: number): Promise<Uint8Array> {
  const ds = new DecompressionStream("gzip");
  const out = new Blob([bytes]).stream().pipeThrough(ds);
  try {
    return await readCapped(out, limit, "decompressed_too_large", "Decompressed payload");
  } catch (e) {
    if (e instanceof HttpError) throw e;
    throw new HttpError(400, "invalid_gzip", "Body is not valid gzip data");
  }
}

export async function gzip(bytes: Uint8Array): Promise<Uint8Array> {
  const out = new Blob([bytes]).stream().pipeThrough(new CompressionStream("gzip"));
  return new Uint8Array(await new Response(out).arrayBuffer());
}

export interface ValidatedBundle {
  /** Bytes to store: always gzip. */
  stored: Uint8Array;
  schemaVersion: number;
  title: string | null;
}

export const SUPPORTED_SCHEMA_VERSIONS = [1];

/**
 * Schema-agnostic validation per spec: body must be gzip (preferred) or plain
 * JSON, decode to a JSON object whose top-level `schemaVersion` is the integer 1.
 */
export async function validateBundle(raw: Uint8Array, maxDecompressed: number): Promise<ValidatedBundle> {
  if (raw.byteLength === 0) throw new HttpError(400, "empty_body", "Request body is empty");
  const wasGzip = isGzip(raw);
  const jsonBytes = wasGzip ? await gunzip(raw, maxDecompressed) : raw;
  if (!wasGzip && jsonBytes.byteLength > maxDecompressed) {
    throw new HttpError(413, "decompressed_too_large", `Payload exceeds ${maxDecompressed} bytes`);
  }

  let doc: unknown;
  try {
    doc = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(jsonBytes));
  } catch {
    throw new HttpError(400, "invalid_json", wasGzip ? "Decompressed body is not valid UTF-8 JSON" : "Body is neither gzip nor valid JSON");
  }
  if (typeof doc !== "object" || doc === null || Array.isArray(doc)) {
    throw new HttpError(400, "invalid_bundle", "Top-level JSON value must be an object");
  }
  const sv = (doc as Record<string, unknown>).schemaVersion;
  if (typeof sv !== "number" || !Number.isInteger(sv)) {
    throw new HttpError(400, "missing_schema_version", "Top-level integer schemaVersion is required");
  }
  if (!SUPPORTED_SCHEMA_VERSIONS.includes(sv)) {
    throw new HttpError(422, "unsupported_schema_version", `schemaVersion ${sv} is not supported (expected 1)`);
  }
  const t = (doc as Record<string, unknown>).title;
  const title = typeof t === "string" && t.trim() ? t.trim().slice(0, 120) : null;

  return { stored: wasGzip ? raw : await gzip(jsonBytes), schemaVersion: sv, title };
}
