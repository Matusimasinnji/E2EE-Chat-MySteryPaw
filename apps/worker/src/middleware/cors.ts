import { createMiddleware } from "hono/factory";
import type { AppEnv, Bindings } from "../env";

const parseAllowedOrigins = (env: Bindings) =>
  new Set(
    env.ALLOWED_ORIGINS.split(",")
      .map((origin) => origin.trim())
      .filter(Boolean)
  );

export const isAllowedOrigin = (env: Bindings, origin: string | null) => {
  if (!origin) {
    return false;
  }
  return parseAllowedOrigins(env).has(origin);
};

export const corsMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const origin = c.req.header("Origin") ?? null;
    const allowed = origin == null || isAllowedOrigin(c.env, origin);

    if (origin && allowed) {
      c.header("Access-Control-Allow-Origin", origin);
      c.header("Access-Control-Allow-Credentials", "true");
      c.header("Vary", "Origin");
    }

    c.header("Access-Control-Allow-Headers", "Content-Type, X-Request-Id, X-CSRF-Token");
    c.header("Access-Control-Allow-Methods", "GET, POST, PATCH, DELETE, OPTIONS");

    if (c.req.method === "OPTIONS") {
      return c.body(null, allowed ? 204 : 403);
    }

    await next();
  });
