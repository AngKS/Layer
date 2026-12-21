// Secrets are not in wrangler.jsonc, so `wrangler types` does not see them.
interface LayerSecrets {
  /**
   * REQUIRED for uploads. POST /v1/prototypes requires `Authorization: Bearer <UPLOAD_TOKEN>`.
   * Unset, shorter than 32 chars, containing whitespace, or `dt_`-prefixed => uploads fail closed (503).
   */
  UPLOAD_TOKEN?: string;
  /** Optional. A second accepted upload token, for zero-downtime rotation (old app builds keep working). */
  UPLOAD_TOKEN_PREVIOUS?: string;
  /** Optional. When set (>=32 chars, != UPLOAD_TOKEN), enables /v1/admin/* moderation endpoints. */
  ADMIN_TOKEN?: string;
}
interface Env extends LayerSecrets {}
declare namespace Cloudflare {
  interface Env extends LayerSecrets {}
}
