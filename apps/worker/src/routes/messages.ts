import { Hono } from "hono";
import {
  conversationIdParamSchema,
  createMessageRequestSchema,
  listMessagesQuerySchema,
  messageIdParamSchema
} from "@e2ee-chat/shared";
import { DEFAULT_PAGE_SIZE } from "@e2ee-chat/config";
import type { AppEnv } from "../env";
import {
  listMessagesForConversation,
  recallMessage,
  selectConversationMember,
  selectConversationForUser,
  selectActiveConversationForUser,
  selectDeviceForUser,
  selectMessageByClientMessageId,
  selectMessageForConversationMember,
  selectTemporaryRoomByConversation,
  updateConversationTimestamp
} from "../db/queries";
import { assertSafeEncryptedHeader } from "../services/crypto-safe";
import { broadcastConversationEvent } from "../services/ws-events";
import { newConversationEventId, newMessageId } from "../utils/ids";
import { fail, HttpError, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const messagesRoutes = new Hono<AppEnv>();

const toMessage = (message: {
  id: string;
  conversation_id: string;
  client_message_id: string | null;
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
  clientMessageId: message.client_message_id,
  senderUserId: message.sender_user_id,
  senderDeviceId: message.sender_device_id,
  ciphertext: message.ciphertext,
  nonce: message.nonce,
  headerJson: message.header_json,
  keyVersion: message.key_version,
  createdAt: message.created_at,
  deletedAt: message.deleted_at ?? null
});

messagesRoutes.post("/", async (c) => {
  const parsed = createMessageRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid encrypted message request.");
  }

  const input = parsed.data;
  try {
    assertSafeEncryptedHeader(input.headerJson);
  } catch {
    throw new HttpError(422, "INVALID_HEADER_JSON", "Message header_json must be a JSON object.");
  }
  const header = JSON.parse(input.headerJson) as Record<string, unknown>;
  if (header.kind === "development-placeholder" && c.env.APP_ENV === "production") {
    return fail(c, 422, "DEVELOPMENT_PLACEHOLDER_DISABLED", "Development placeholder messages are disabled.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(c.env.DB, input.conversationId, user.id);
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }
  if (conversation.kind === "group") {
    if (!input.keyVersion || input.keyVersion !== conversation.current_key_version) {
      return fail(c, 409, "STALE_KEY_VERSION", "Group messages must use the current key version.");
    }
  }
  if (conversation.kind === "temporary") {
    const room = await selectTemporaryRoomByConversation(c.env.DB, input.conversationId);
    if (!room || room.closed_at !== null || room.closes_at <= nowUnixMs()) {
      return fail(c, 409, "TEMPORARY_ROOM_CLOSED", "Temporary room is closed.");
    }
    if (input.keyVersion !== undefined && input.keyVersion !== 0) {
      return fail(c, 422, "INVALID_KEY_VERSION", "Temporary room messages must use key version 0.");
    }
  }

  const device = await selectDeviceForUser(c.env.DB, input.senderDeviceId, user.id);
  if (!device) {
    return fail(c, 404, "DEVICE_NOT_FOUND", "Sender device was not found.");
  }

  const createdAt = nowUnixMs();
  if (input.clientMessageId) {
    const existing = await selectMessageByClientMessageId(
      c.env.DB,
      input.conversationId,
      user.id,
      input.clientMessageId
    );
    if (existing) {
      return ok(c, { message: toMessage(existing) });
    }
  }
  const message = {
    id: newMessageId(),
    conversation_id: input.conversationId,
    client_message_id: input.clientMessageId ?? null,
    sender_user_id: user.id,
    sender_device_id: input.senderDeviceId,
    ciphertext: input.ciphertext,
    nonce: input.nonce,
    header_json: input.headerJson,
    key_version: conversation.kind === "temporary" ? 0 : (input.keyVersion ?? null),
    created_at: createdAt,
    deleted_at: null
  };

  const eventId = newConversationEventId();
  await c.env.DB.batch([
    c.env.DB
      .prepare(
        `INSERT INTO messages (
          id, conversation_id, client_message_id, sender_user_id, sender_device_id,
          ciphertext, nonce, header_json, key_version, created_at, deleted_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(
        message.id,
        message.conversation_id,
        message.client_message_id,
        message.sender_user_id,
        message.sender_device_id,
        message.ciphertext,
        message.nonce,
        message.header_json,
        message.key_version,
        message.created_at,
        message.deleted_at
      ),
    c.env.DB
      .prepare(
        `UPDATE conversations
        SET updated_at = ?,
            first_message_at = COALESCE(first_message_at, ?),
            last_message_at = ?,
            message_count = message_count + 1
        WHERE id = ? AND deleted_at IS NULL`
      )
      .bind(createdAt, createdAt, createdAt, input.conversationId),
    c.env.DB
      .prepare(
        `INSERT INTO conversation_events (
          id, conversation_id, actor_user_id, event_type, target_user_id, key_version, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(
        eventId,
        input.conversationId,
        user.id,
        "message_created",
        null,
        message.key_version,
        createdAt
      )
  ]);
  await broadcastConversationEvent(c.env, {
    type: "message_created",
    conversationId: input.conversationId,
    messageId: message.id,
    timestamp: createdAt
  });

  return ok(
    c,
    {
      message: toMessage(message)
    },
    201
  );
});

messagesRoutes.get("/:conversationId", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const query = listMessagesQuerySchema.safeParse(c.req.query());
  if (!params.success || !query.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid messages request.");
  }

  const conversation = await selectConversationForUser(
    c.env.DB,
    params.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const limit = query.data.limit ?? DEFAULT_PAGE_SIZE;
  const cursorRaw = query.data.cursor;
  const cursor = cursorRaw != null ? parseInt(cursorRaw, 10) : undefined;
  if (cursorRaw != null && (isNaN(cursor as number) || (cursor as number) <= 0)) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid cursor value.");
  }

  const result = await listMessagesForConversation(
    c.env.DB,
    params.data.conversationId,
    c.get("user").id,
    limit + 1,
    cursor as number | undefined
  );

  const messages = result.results.slice(0, limit);
  const hasMore = result.results.length > limit;

  return ok(c, {
    messages: messages.map(toMessage),
    hasMore
  });
});

messagesRoutes.delete("/:messageId", async (c) => {
  const params = messageIdParamSchema.safeParse(c.req.param());
  if (!params.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid message id.");
  }

  const user = c.get("user");
  const message = await selectMessageForConversationMember(c.env.DB, params.data.messageId, user.id);
  if (!message) {
    return fail(c, 404, "MESSAGE_NOT_FOUND", "Message was not found.");
  }
  const actor = await selectConversationMember(c.env.DB, message.conversation_id, user.id);
  const canModerate = actor?.role === "owner" || actor?.role === "admin";
  if (message.sender_user_id !== user.id && !canModerate) {
    return fail(c, 403, "MESSAGE_RECALL_FORBIDDEN", "Cannot recall this message.");
  }

  const recalledAt = nowUnixMs();
  await recallMessage(c.env.DB, params.data.messageId, recalledAt);
  await updateConversationTimestamp(c.env.DB, message.conversation_id, recalledAt);
  await broadcastConversationEvent(c.env, {
    type: "message_recalled",
    conversationId: message.conversation_id,
    messageId: params.data.messageId,
    timestamp: recalledAt
  });

  return ok(c, {
    message: toMessage({
      ...message,
      ciphertext: "recalled",
      nonce: "recalled",
      header_json: '{"kind":"message_recalled"}',
      deleted_at: recalledAt
    })
  });
});
