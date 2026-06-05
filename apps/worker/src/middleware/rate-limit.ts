import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { fail } from "../utils/json";

const MAX_REQUEST_BODY_BYTES = 256 * 1024;
const RATE_LIMIT_WINDOW_MS = 60 * 1000;

type RateLimitRule = {
  key: string;
  limit: number;
};

type RateLimitEntry = {
  count: number;
  resetAt: number;
};

const rateLimitStore = new Map<string, RateLimitEntry>();

const clientAddress = (c: { req: { header(name: string): string | undefined } }) => {
  const cfIp = c.req.header("CF-Connecting-IP")?.trim();
  if (cfIp) {
    return cfIp;
  }
  const forwardedFor = c.req.header("X-Forwarded-For")?.split(",")[0]?.trim();
  if (forwardedFor) {
    return forwardedFor;
  }
  return null;
};

const matchSensitiveRoute = (method: string, path: string): RateLimitRule | null => {
  if (method === "POST" && path === "/auth/register") {
    return { key: "auth-register", limit: 10 };
  }
  if (method === "POST" && path === "/auth/login") {
    return { key: "auth-login", limit: 12 };
  }
  if (method === "POST" && path === "/auth/guest") {
    return { key: "auth-guest", limit: 6 };
  }
  if (method === "POST" && path === "/keys/prekeys/consume") {
    return { key: "prekey-consume", limit: 30 };
  }
  return null;
};

const enforceFixedWindow = (bucketKey: string, limit: number, now: number) => {
  const existing = rateLimitStore.get(bucketKey);
  if (!existing || existing.resetAt <= now) {
    rateLimitStore.set(bucketKey, {
      count: 1,
      resetAt: now + RATE_LIMIT_WINDOW_MS
    });
    return { allowed: true, retryAfterSeconds: 0 };
  }
  if (existing.count >= limit) {
    return {
      allowed: false,
      retryAfterSeconds: Math.max(1, Math.ceil((existing.resetAt - now) / 1000))
    };
  }
  existing.count += 1;
  return { allowed: true, retryAfterSeconds: 0 };
};

export const rateLimitMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const contentLength = c.req.header("Content-Length");
    if (contentLength && Number(contentLength) > MAX_REQUEST_BODY_BYTES) {
      return fail(c, 413, "REQUEST_TOO_LARGE", "Request body is too large.");
    }

    const rule = matchSensitiveRoute(c.req.method, c.req.path);
    if (rule) {
      const address = clientAddress(c);
      if (!address) {
        c.header("X-RateLimit-Policy", "mvp-skeleton");
        await next();
        return;
      }
      const now = Date.now();
      const bucketKey = `${rule.key}:${address}`;
      const decision = enforceFixedWindow(bucketKey, rule.limit, now);
      if (!decision.allowed) {
        c.header("Retry-After", String(decision.retryAfterSeconds));
        return fail(c, 429, "RATE_LIMITED", "Too many requests. Please retry later.");
      }
    }

    c.header("X-RateLimit-Policy", "mvp-skeleton");
    await next();
  });
