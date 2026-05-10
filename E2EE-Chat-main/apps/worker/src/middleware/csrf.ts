import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { isAllowedOrigin } from "./cors";
import { fail } from "../utils/json";

const SAFE_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);

export const csrfMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    if (SAFE_METHODS.has(c.req.method)) {
      await next();
      return;
    }

    const origin = c.req.header("Origin") ?? null;
    if (!isAllowedOrigin(c.env, origin)) {
      return fail(c, 403, "CSRF_ORIGIN_DENIED", "Request origin is not allowed.");
    }

    await next();
  });
