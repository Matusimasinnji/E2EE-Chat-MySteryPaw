import { Hono } from "hono";
import { syncQuerySchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import { listSyncConversationsForUser, listSyncMessagesForUser } from "../db/queries";
import { fail, ok } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const syncRoutes = new Hono<AppEnv>();

const DEFAULT_SYNC_LIMIT = 100;

const toConversation = (conversation: {
  id: string;
  title: string | null;
  created_by_user_id: string;
  created_at: number;
  updated_at: number;
}) => ({
  id: conversation.id,
  title: conversation.title,
  createdByUserId: conversation.created_by_user_id,
  createdAt: conversation.created_at,
  updatedAt: conversation.updated_at
});

const toMessage = (message: {
  id: string;
  conversation_id: string;
  sender_user_id: string;
  sender_device_id: string;
  ciphertext: string;
  nonce: string;
  header_json: string;
  created_at: number;
}) => ({
  id: message.id,
  conversationId: message.conversation_id,
  senderUserId: message.sender_user_id,
  senderDeviceId: message.sender_device_id,
  ciphertext: message.ciphertext,
  nonce: message.nonce,
  headerJson: message.header_json,
  createdAt: message.created_at
});

syncRoutes.get("/", async (c) => {
  const parsed = syncQuerySchema.safeParse(c.req.query());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid sync query.");
  }

  const limit = parsed.data.limit ?? DEFAULT_SYNC_LIMIT;
  const since = parsed.data.since ?? 0;
  const user = c.get("user");
  const queryLimit = limit + 1;
  const [conversations, messages] = await Promise.all([
    listSyncConversationsForUser(c.env.DB, user.id, since, queryLimit),
    listSyncMessagesForUser(c.env.DB, user.id, since, queryLimit)
  ]);
  const conversationRows = conversations.results.slice(0, limit);
  const messageRows = messages.results.slice(0, limit);

  return ok(c, {
    serverTime: nowUnixMs(),
    conversations: conversationRows.map(toConversation),
    messages: messageRows.map(toMessage),
    hasMore: conversations.results.length > limit || messages.results.length > limit
  });
});
