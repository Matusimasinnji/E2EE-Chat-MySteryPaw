import { Hono } from "hono";
import {
  conversationIdParamSchema,
  createMessageRequestSchema,
  listMessagesQuerySchema
} from "@e2ee-chat/shared";
import { DEFAULT_PAGE_SIZE } from "@e2ee-chat/config";
import type { AppEnv } from "../env";
import {
  insertMessage,
  listMessagesForConversation,
  selectConversationForUser,
  selectDeviceForUser,
  updateConversationTimestamp
} from "../db/queries";
import { assertSafeEncryptedHeader } from "../services/crypto-safe";
import { newMessageId } from "../utils/ids";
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
  created_at: number;
}) => ({
  id: message.id,
  conversationId: message.conversation_id,
  clientMessageId: message.client_message_id,
  senderUserId: message.sender_user_id,
  senderDeviceId: message.sender_device_id,
  ciphertext: message.ciphertext,
  nonce: message.nonce,
  headerJson: message.header_json,
  createdAt: message.created_at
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

  const user = c.get("user");
  const conversation = await selectConversationForUser(c.env.DB, input.conversationId, user.id);
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const device = await selectDeviceForUser(c.env.DB, input.senderDeviceId, user.id);
  if (!device) {
    return fail(c, 404, "DEVICE_NOT_FOUND", "Sender device was not found.");
  }

  const createdAt = nowUnixMs();
  const message = {
    id: newMessageId(),
    conversation_id: input.conversationId,
    client_message_id: input.clientMessageId ?? null,
    sender_user_id: user.id,
    sender_device_id: input.senderDeviceId,
    ciphertext: input.ciphertext,
    nonce: input.nonce,
    header_json: input.headerJson,
    created_at: createdAt,
    deleted_at: null
  };

  await insertMessage(c.env.DB, message);
  await updateConversationTimestamp(c.env.DB, input.conversationId, createdAt);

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

  const result = await listMessagesForConversation(
    c.env.DB,
    params.data.conversationId,
    query.data.limit ?? DEFAULT_PAGE_SIZE
  );

  return ok(c, {
    messages: result.results.map(toMessage)
  });
});
