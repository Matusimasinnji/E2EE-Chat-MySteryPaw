import { Hono } from "hono";
import type { AppEnv } from "./env";
import { errorHandler } from "./middleware/error";
import { corsMiddleware } from "./middleware/cors";
import { csrfMiddleware } from "./middleware/csrf";
import { rateLimitMiddleware } from "./middleware/rate-limit";
import { requestIdMiddleware } from "./middleware/request-id";
import { requireSessionMiddleware } from "./middleware/auth";
import { securityHeadersMiddleware } from "./middleware/security-headers";
import { attachmentsRoutes } from "./routes/attachments";
import { publicAuthRoutes, protectedAuthRoutes } from "./routes/auth";
import { conversationsRoutes } from "./routes/conversations";
import { devicesRoutes, publicDeviceRoutes } from "./routes/devices";
import { healthRoutes } from "./routes/health";
import { keysRoutes } from "./routes/keys";
import { meRoutes } from "./routes/me";
import { messagesRoutes } from "./routes/messages";
import { syncRoutes } from "./routes/sync";
import { websocketRoutes } from "./routes/websocket";

export const createApp = () => {
  const app = new Hono<AppEnv>();

  app.onError(errorHandler);
  app.use("*", requestIdMiddleware());
  app.use("*", corsMiddleware());
  app.use("*", securityHeadersMiddleware());
  app.use("*", rateLimitMiddleware());
  app.use("*", csrfMiddleware());

  app.route("/health", healthRoutes);
  app.route("/auth", publicAuthRoutes);

  app.use("*", requireSessionMiddleware());
  app.route("/auth", protectedAuthRoutes);
  app.route("/me", meRoutes);
  app.route("/devices", devicesRoutes);
  app.route("/users", publicDeviceRoutes);
  app.route("/keys", keysRoutes);
  app.route("/conversations", conversationsRoutes);
  app.route("/messages", messagesRoutes);
  app.route("/sync", syncRoutes);
  app.route("/attachments", attachmentsRoutes);
  app.route("/ws", websocketRoutes);

  return app;
};
