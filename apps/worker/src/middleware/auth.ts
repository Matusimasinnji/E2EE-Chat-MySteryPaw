import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { readCurrentSession } from "../services/session";
import { fail } from "../utils/json";

const readBearerToken = (authorization: string | undefined): string | null => {
  if (!authorization) {
    return null;
  }
  const [scheme, token] = authorization.trim().split(/\s+/, 2);
  if (scheme?.toLowerCase() !== "bearer" || !token) {
    return null;
  }
  return token;
};

const readWebSocketQueryToken = (url: string): string | null => {
  const parsed = new URL(url);
  if (!parsed.pathname.startsWith("/ws/")) {
    return null;
  }
  return parsed.searchParams.get("token");
};

export const requireSessionMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const current = await readCurrentSession(
      c.env,
      c.req.header("Cookie"),
      readBearerToken(c.req.header("Authorization")) ?? readWebSocketQueryToken(c.req.url)
    );
    if (!current) {
      return fail(c, 401, "UNAUTHORIZED", "Authentication required.");
    }

    c.set("user", current.user);
    c.set("sessionId", current.sessionId);
    await next();
  });
