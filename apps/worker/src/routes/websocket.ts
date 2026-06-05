import { Hono } from "hono";
import { conversationIdParamSchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import { selectActiveConversationForUser } from "../db/queries";
import { isAllowedOrigin, normalizeOriginHeader } from "../middleware/cors";
import { fail } from "../utils/json";

export const websocketRoutes = new Hono<AppEnv>();

websocketRoutes.get("/rooms/:conversationId", async (c) => {
  const parsed = conversationIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    parsed.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const upgrade = c.req.header("Upgrade");
  if (upgrade !== "websocket") {
    return fail(c, 426, "WEBSOCKET_REQUIRED", "WebSocket upgrade is required.");
  }
  const origin = normalizeOriginHeader(c.req.header("Origin") ?? null);
  const hasBearer = (c.req.header("Authorization") ?? "").trim().length > 0;
  if (origin == null) {
    if (!hasBearer) {
      return fail(c, 403, "WS_ORIGIN_REQUIRED", "WebSocket origin is required.");
    }
  } else if (!isAllowedOrigin(c.env, origin, c.req.url)) {
    return fail(c, 403, "WS_ORIGIN_DENIED", "WebSocket origin is not allowed.");
  }

  const roomId = c.env.CHAT_ROOMS.idFromName(parsed.data.conversationId);
  const upstreamUrl = new URL(c.req.url);
  upstreamUrl.searchParams.set("userId", c.get("user").id);
  const forwardRequest = new Request(upstreamUrl.toString(), c.req.raw);
  return c.env.CHAT_ROOMS.get(roomId).fetch(forwardRequest);
});
