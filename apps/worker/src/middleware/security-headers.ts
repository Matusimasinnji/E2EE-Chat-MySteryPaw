import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";

export const securityHeadersMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    await next();
    c.header("X-Content-Type-Options", "nosniff");
    c.header("Referrer-Policy", "no-referrer");
    c.header("Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    c.header("Cross-Origin-Resource-Policy", "same-site");
  });
