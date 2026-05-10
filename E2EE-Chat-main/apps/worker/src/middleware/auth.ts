import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { readCurrentSession } from "../services/session";
import { fail } from "../utils/json";

export const requireSessionMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    const current = await readCurrentSession(c.env, c.req.header("Cookie"));
    if (!current) {
      return fail(c, 401, "UNAUTHORIZED", "Authentication required.");
    }

    c.set("user", current.user);
    c.set("sessionId", current.sessionId);
    await next();
  });
