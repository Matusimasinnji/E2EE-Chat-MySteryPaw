import type { AppEnv } from "../env";

type WsEventPayload = {
  type: string;
  conversationId: string;
  messageId?: string;
  eventId?: string;
  timestamp: number;
};

export const broadcastConversationEvent = async (
  env: AppEnv["Bindings"],
  payload: WsEventPayload
) => {
  const roomId = env.CHAT_ROOMS.idFromName(payload.conversationId);
  await env.CHAT_ROOMS.get(roomId).fetch("https://internal/internal/broadcast", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(payload)
  });
};

export const disconnectConversationUser = async (
  env: AppEnv["Bindings"],
  conversationId: string,
  userId: string
) => {
  const roomId = env.CHAT_ROOMS.idFromName(conversationId);
  await env.CHAT_ROOMS.get(roomId).fetch("https://internal/internal/disconnect-user", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ userId })
  });
};

export const disconnectConversationSockets = async (
  env: AppEnv["Bindings"],
  conversationId: string
) => {
  const roomId = env.CHAT_ROOMS.idFromName(conversationId);
  await env.CHAT_ROOMS.get(roomId).fetch("https://internal/internal/disconnect-all", {
    method: "POST"
  });
};

