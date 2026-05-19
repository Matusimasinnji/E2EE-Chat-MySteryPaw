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

