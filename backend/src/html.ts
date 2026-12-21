import type { Config } from "./config";

/** The only inline script; its hash is pinned in the page CSP. */
export const PAGE_SCRIPT =
  `if(/iP(hone|ad|od)/.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1))document.documentElement.className="apple"`;

const esc = (s: string) =>
  s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

export type PageKind = "active" | "landing" | "not_found" | "revoked";

export function prototypePage(cfg: Config, opts: { kind: PageKind; id?: string; title?: string | null; url?: string }): string {
  const { kind } = opts;
  const heading =
    kind === "active" ? opts.title || "Layer prototype"
    : kind === "landing" ? "Layer prototypes"
    : kind === "revoked" ? "This prototype was removed"
    : "Prototype not found";
  const desc =
    kind === "active" ? "An interactive prototype made with Layer. Open on iPhone or iPad to try it instantly."
    : kind === "landing" ? "Interactive prototypes made with Layer, the iPad and iPhone design app."
    : kind === "revoked" ? "The publisher removed this shared prototype."
    : "This link has expired or never existed. Shared prototypes last 30 days.";

  // Smart App Banner + App Clip card. Omitted until the App Store ID is configured
  // (an invalid app-id would break the banner rather than help).
  const appMeta =
    cfg.appStoreId && cfg.appClipBundleId && (kind === "active" || kind === "landing")
      ? `<meta name="apple-itunes-app" content="app-id=${esc(cfg.appStoreId)}, app-clip-bundle-id=${esc(cfg.appClipBundleId)}, app-clip-display=card">`
      : "";
  const ogUrl = opts.url ? `<meta property="og:url" content="${esc(opts.url)}">` : "";
  const robots = kind === "landing" ? "" : `<meta name="robots" content="noindex">`;

  const body =
    kind === "active" || kind === "landing"
      ? `<p>${esc(desc)}</p>
<p class="ios">On iPhone or iPad, tap <b>Open</b> on the App Clip card at the top of this page.</p>
<p class="other">This prototype opens on <b>iPhone or iPad</b>. Open this link on an iOS or iPadOS device (scan it, AirDrop it, or send it to yourself) to try it.</p>`
      : `<p>${esc(desc)}</p>`;

  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(heading)}</title>
<meta property="og:type" content="website">
<meta property="og:site_name" content="Layer">
<meta property="og:title" content="${esc(heading)}">
<meta property="og:description" content="${esc(desc)}">
${ogUrl}
${appMeta}
${robots}
<style>
body{font:17px/1.45 -apple-system,system-ui,sans-serif;margin:0;padding:12vh 24px;text-align:center;color:#111;background:#fafafa}
@media (prefers-color-scheme:dark){body{color:#eee;background:#111}}
main{max-width:30em;margin:auto}h1{font-size:1.6em;margin:0 0 .5em}
.ios{display:none}html.apple .ios{display:block}html.apple .other{display:none}
</style>
</head><body><main>
<h1>${esc(heading)}</h1>
${body}
</main>
<script>${PAGE_SCRIPT}</script>
</body></html>`;
}
