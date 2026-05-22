import { Hono } from "hono";
import { syncQuerySchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  listSyncConversationsForUser,
  listSyncEventsForUser,
  listSyncMessagesForUser
} from "../db/queries";
import { fail, ok } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const syncRoutes = new Hono<AppEnv>();

const DEFAULT_SYNC_LIMIT = 100;

const toConversation = (conversation: {
  id: string;
  title: string | null;
  avatar_url: string | null;
  kind: string;
  current_key_version: number | null;
  created_by_user_id: string;
  created_at: number;
  updated_at: number;
}) => ({
  id: conversation.id,
  title: conversation.title,
  avatarUrl: conversation.avatar_url ?? null,
  kind: conversation.kind ?? "direct",
  currentKeyVersion: conversation.current_key_version ?? null,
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
  key_version: number | null;
  created_at: number;
  deleted_at?: number | null;
}) => ({
  id: message.id,
  conversationId: message.conversation_id,
  senderUserId: message.sender_user_id,
  senderDeviceId: message.sender_device_id,
  ciphertext: message.ciphertext,
  nonce: message.nonce,
  headerJson: message.header_json,
  keyVersion: message.key_version,
  createdAt: message.created_at,
  deletedAt: message.deleted_at ?? null
});

const toEvent = (event: {
  id: string;
  conversation_id: string;
  actor_user_id: string | null;
  event_type: string;
  target_user_id: string | null;
  key_version: number | null;
  created_at: number;
}) => ({
  id: event.id,
  conversationId: event.conversation_id,
  actorUserId: event.actor_user_id,
  eventType: event.event_type,
  targetUserId: event.target_user_id,
  keyVersion: event.key_version,
  createdAt: event.created_at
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
  const [conversations, messages, events] = await Promise.all([
    listSyncConversationsForUser(c.env.DB, user.id, since, queryLimit),
    listSyncMessagesForUser(c.env.DB, user.id, since, queryLimit),
    listSyncEventsForUser(c.env.DB, user.id, since, queryLimit)
  ]);
  const conversationRows = conversations.results.slice(0, limit);
  const messageRows = messages.results.slice(0, limit);
  const eventRows = events.results.slice(0, limit);
  const hasMore =
    conversations.results.length > limit ||
    messages.results.length > limit ||
    events.results.length > limit;
  const maxCursor = <T>(rows: T[], value: (row: T) => number) =>
    rows.reduce((cursor, row) => Math.max(cursor, value(row)), since);

  return ok(c, {
    serverTime: nowUnixMs(),
    nextCursor: {
      conversations: maxCursor(conversationRows, (row) => row.updated_at),
      messages: maxCursor(messageRows, (row) => row.created_at),
      events: maxCursor(eventRows, (row) => row.created_at)
    },
    conversations: conversationRows.map(toConversation),
    messages: messageRows.map(toMessage),
    events: eventRows.map(toEvent),
    hasMore
  });
});
