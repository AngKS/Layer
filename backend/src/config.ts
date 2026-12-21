export interface Config {
  publicBaseUrl: string | null;
  appleTeamId: string | null;
  appBundleId: string | null;
  appClipBundleId: string | null;
  appStoreId: string | null;
  expiryDays: number;
  maxUploadBytes: number;
  maxDecompressedBytes: number;
  postLimitPerHour: number;
  /** Valid upload bearer token, or null when unset/unsafe (uploads then fail closed). */
  uploadToken: string | null;
  /** Additional accepted upload tokens (rotation). Only used when uploadToken is valid. */
  uploadTokensPrevious: string[];
  adminToken: string | null;
}

const blank = (v: unknown): string | null => {
  if (typeof v !== "string") return null;
  const t = v.trim();
  // Treat obvious placeholders as unset so they can never leak into AASA.
  if (!t || /^<.*>$/.test(t) || /REPLACE|CHANGE_ME|TODO/i.test(t)) return null;
  return t;
};

const int = (v: unknown, fallback: number, min = 1): number => {
  const n = Number.parseInt(String(v ?? ""), 10);
  return Number.isFinite(n) && n >= min ? n : fallback;
};

export function loadConfig(env: Env): Config {
  const bundle = blank(env.APP_BUNDLE_ID);
  const uploadToken = validUploadToken(env.UPLOAD_TOKEN);
  const adminToken = blank(env.ADMIN_TOKEN);
  return {
    publicBaseUrl: blank(env.PUBLIC_BASE_URL)?.replace(/\/+$/, "") ?? null,
    appleTeamId: blank(env.APPLE_TEAM_ID),
    appBundleId: bundle,
    appClipBundleId: blank(env.APP_CLIP_BUNDLE_ID) ?? (bundle ? `${bundle}.Clip` : null),
    appStoreId: blank(env.APP_STORE_ID),
    expiryDays: int(env.EXPIRY_DAYS, 30),
    maxUploadBytes: int(env.MAX_UPLOAD_BYTES, 5 * 1024 * 1024),
    maxDecompressedBytes: int(env.MAX_DECOMPRESSED_BYTES, 25 * 1024 * 1024),
    postLimitPerHour: int(env.POST_LIMIT_PER_HOUR, 30),
    uploadToken,
    uploadTokensPrevious: [validUploadToken(env.UPLOAD_TOKEN_PREVIOUS)].filter((t): t is string => !!t && t !== uploadToken),
    // Admin is disabled if it reuses the upload token (tokens must not be interchangeable).
    adminToken: adminToken && adminToken.length >= MIN_UPLOAD_TOKEN_LENGTH && adminToken !== uploadToken && adminToken !== blank(env.UPLOAD_TOKEN_PREVIOUS) ? adminToken : null,
  };
}

export const MIN_UPLOAD_TOKEN_LENGTH = 32;

/**
 * The upload token must be long, contain no whitespace, and must not look like a
 * per-prototype delete token (`dt_…`), so the two token types can never be confused.
 */
export function validUploadToken(v: unknown): string | null {
  const t = blank(v);
  if (!t || t.length < MIN_UPLOAD_TOKEN_LENGTH || /\s/.test(t) || t.startsWith("dt_")) return null;
  return t;
}
