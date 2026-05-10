import { Hono } from "hono";
import type { AppEnv } from "../env";
import { ok } from "../utils/json";

export const healthRoutes = new Hono<AppEnv>();

healthRoutes.get("/", (c) =>
  ok(c, {
    status: "ok",
    service: "e2ee-chat-worker",
    environment: c.env.APP_ENV
  })
);
