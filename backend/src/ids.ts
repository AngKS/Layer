const ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

/** Uniform base62 string via rejection sampling (no modulo bias). */
export function randomBase62(length: number): string {
  let out = "";
  while (out.length < length) {
    const bytes = crypto.getRandomValues(new Uint8Array(length * 2));
    for (const b of bytes) {
      if (b < 248) out += ALPHABET[b % 62]; // 248 = 62*4
      if (out.length === length) break;
    }
  }
  return out;
}

export const ID_LENGTH = 12; // 62^12 ≈ 2^71.4
export const ID_RE = /^[0-9A-Za-z]{12}$/;
export const newPrototypeId = () => randomBase62(ID_LENGTH);
/** 32 base62 chars ≈ 190 bits. Only its SHA-256 is stored. */
export const DELETE_TOKEN_PREFIX = "dt_";
export const newDeleteToken = () => `${DELETE_TOKEN_PREFIX}${randomBase62(32)}`;

export async function sha256Hex(data: ArrayBuffer | Uint8Array | string): Promise<string> {
  const buf = typeof data === "string" ? new TextEncoder().encode(data) : data;
  const digest = await crypto.subtle.digest("SHA-256", buf);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Constant-time string compare (via fixed-length digests). */
export async function safeEqual(a: string, b: string): Promise<boolean> {
  const [da, db] = await Promise.all([
    crypto.subtle.digest("SHA-256", new TextEncoder().encode(a)),
    crypto.subtle.digest("SHA-256", new TextEncoder().encode(b)),
  ]);
  return crypto.subtle.timingSafeEqual(da, db);
}
