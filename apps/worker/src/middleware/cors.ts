import { createMiddleware } from "hono/factory";
import type { AppEnv, Bindings } from "../env";

const parseAllowedOrigins = (env: Bindings) =>
  env.ALLOWED_ORIGINS.split(",")
    .map((origin) => origin.trim())
    .filter(Boolean);

const isSameOriginRequest = (origin: string, requestUrl?: string) => {
  if (!requestUrl) {
    return false;
  }
  try {
    return new URL(requestUrl).origin === origin;
  } catch {
    return false;
  }
};

export const isAllowedOrigin = (env: Bindings, origin: string | null, requestUrl?: string) => {
  if (!origin) {
    return null;
  }
  const normalized = origin.trim();
  if (!normalized || normalized.toLowerCase() === "null") {
    return null;
  }
  return normalized;
};

const isSameOriginRequest = (origin: string, requestUrl?: string) => {
  if (!requestUrl) {
    return false;
  }
  try {
    return new URL(requestUrl).origin === origin;
  } catch {
    return false;
  }
  if (isSameOriginRequest(origin, requestUrl)) {
    return true;
  }

  return parseAllowedOrigins(env).some(
    (allowedOrigin) => allowedOrigin === "*" || allowedOrigin === origin
  );
};

export const corsMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const origin = c.req.header("Origin") ?? null;
    const allowed = origin == null || isAllowedOrigin(c.env, origin, c.req.url);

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
