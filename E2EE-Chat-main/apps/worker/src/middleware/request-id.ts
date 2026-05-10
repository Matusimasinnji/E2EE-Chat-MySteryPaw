import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { newRequestId } from "../utils/ids";

export const requestIdMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const requestId = c.req.header("X-Request-Id") ?? newRequestId();
    c.set("requestId", requestId);
    await next();
    c.header("X-Request-Id", requestId);
  });
