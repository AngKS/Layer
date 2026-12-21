import { DurableObject } from "cloudflare:workers";

export interface LimitResult {
  allowed: boolean;
  remaining: number;
  retryAfter: number; // seconds
}

interface WindowState {
  start: number; // ms, start of current window
  current: number;
  previous: number;
}

/**
 * Sliding-window-counter limiter; one instance per client key (IP or IPv6 /64).
 * SQLite-backed Durable Object storage; state self-deletes via alarm when idle.
 */
export class UploadRateLimiter extends DurableObject<Env> {
  async consume(limit: number, windowSeconds: number): Promise<LimitResult> {
    const windowMs = windowSeconds * 1000;
    const now = Date.now();
    const start = Math.floor(now / windowMs) * windowMs;
    let s = (await this.ctx.storage.get<WindowState>("w")) ?? { start, current: 0, previous: 0 };
    if (s.start !== start) {
      s = { start, current: 0, previous: s.start === start - windowMs ? s.current : 0 };
    }
    const weight = 1 - (now - start) / windowMs;
    const estimate = s.previous * weight + s.current;
    if (estimate + 1 > limit) {
      // Seconds until the estimate drops below the limit (bounded by window end).
      let retry = Math.ceil((start + windowMs - now) / 1000);
      if (s.previous > 0 && s.current < limit) {
        const needWeight = (limit - 1 - s.current) / s.previous; // weight at which a slot frees up
        const at = start + (1 - needWeight) * windowMs;
        retry = Math.max(1, Math.ceil((at - now) / 1000));
      }
      return { allowed: false, remaining: 0, retryAfter: retry };
    }
    s.current += 1;
    await this.ctx.storage.put("w", s);
    await this.ctx.storage.setAlarm(start + 2 * windowMs + 1000);
    return { allowed: true, remaining: Math.max(0, Math.floor(limit - estimate - 1)), retryAfter: 0 };
  }

  async alarm(): Promise<void> {
    await this.ctx.storage.deleteAll();
  }
}

/** Rate-limit key: full IPv4, or the /64 prefix for IPv6. */
export function clientKey(req: Request): string {
  const ip = req.headers.get("CF-Connecting-IP") ?? "unknown";
  if (!ip.includes(":")) return ip;
  const parts = ip.split("::")[0]!.split(":");
  // Expand enough to get the first 4 hextets; '::' compression pads with zeros.
  const full = ip.includes("::")
    ? [...parts, ...Array(8).fill("0")].slice(0, 4)
    : ip.split(":").slice(0, 4);
  return `${full.map((h) => h.toLowerCase() || "0").join(":")}::/64`;
}
