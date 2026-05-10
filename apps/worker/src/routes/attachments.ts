import { Hono } from "hono";
import {
  completeAttachmentRequestSchema,
  createUploadUrlRequestSchema
} from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  completeAttachment,
  insertAttachment,
  selectAttachmentForUser,
  selectConversationForUser
} from "../db/queries";
import { buildAttachmentObjectKey, createUploadPlaceholder } from "../services/r2";
import { newAttachmentId } from "../utils/ids";
import { fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const attachmentsRoutes = new Hono<AppEnv>();

attachmentsRoutes.post("/create-upload-url", async (c) => {
  const parsed = createUploadUrlRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid attachment upload request.");
  }

  const user = c.get("user");
  const input = parsed.data;
  const conversation = await selectConversationForUser(c.env.DB, input.conversationId, user.id);
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const attachmentId = newAttachmentId();
  const objectKey = buildAttachmentObjectKey(user.id, input.conversationId, attachmentId);
  const createdAt = nowUnixMs();

  await insertAttachment(c.env.DB, {
    id: attachmentId,
    conversation_id: input.conversationId,
    uploader_user_id: user.id,
    r2_object_key: objectKey,
    byte_size: input.byteSize,
    mime_hint: input.mimeHint,
    completed_at: null,
    created_at: createdAt
  });

  return ok(
    c,
    {
      attachment: {
        id: attachmentId,
        conversationId: input.conversationId,
        byteSize: input.byteSize,
        mimeHint: input.mimeHint,
        createdAt
      },
      upload: createUploadPlaceholder(objectKey)
    },
    201
  );
});

attachmentsRoutes.post("/complete", async (c) => {
  const parsed = completeAttachmentRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid attachment completion request.");
  }

  const user = c.get("user");
  const input = parsed.data;
  const conversation = await selectConversationForUser(c.env.DB, input.conversationId, user.id);
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const attachment = await selectAttachmentForUser(
    c.env.DB,
    input.attachmentId,
    input.conversationId,
    user.id
  );
  if (!attachment) {
    return fail(c, 404, "ATTACHMENT_NOT_FOUND", "Attachment was not found.");
  }

  const completedAt = nowUnixMs();
  await completeAttachment(c.env.DB, input.attachmentId, input.ciphertextSha256 ?? null, completedAt);

  return ok(c, {
    attachment: {
      id: input.attachmentId,
      completedAt
    }
  });
});
