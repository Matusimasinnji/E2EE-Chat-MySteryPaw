import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { fail } from "../utils/json";

const MAX_REQUEST_BODY_BYTES = 256 * 1024;

export const rateLimitMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const contentLength = c.req.header("Content-Length");
    if (contentLength && Number(contentLength) > MAX_REQUEST_BODY_BYTES) {
      return fail(c, 413, "REQUEST_TOO_LARGE", "Request body is too large.");
    }

    c.header("X-RateLimit-Policy", "mvp-skeleton");
    await next();
  });
