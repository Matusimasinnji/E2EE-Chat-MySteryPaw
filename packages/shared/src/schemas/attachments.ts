import { ALLOWED_ATTACHMENT_MIME_HINTS, MAX_ATTACHMENT_BYTES } from "@e2ee-chat/config";
import { z } from "zod";

export const attachmentMimeHintSchema = z.enum(ALLOWED_ATTACHMENT_MIME_HINTS);

export const createUploadUrlRequestSchema = z.object({
  conversationId: z.string().min(1).max(128),
  byteSize: z.number().int().positive().max(MAX_ATTACHMENT_BYTES),
  mimeHint: attachmentMimeHintSchema
}).strict();

export const completeAttachmentRequestSchema = z.object({
  attachmentId: z.string().min(1).max(128),
  conversationId: z.string().min(1).max(128),
  ciphertextSha256: z.string().trim().regex(/^[a-f0-9]{64}$/i)
}).strict();

export const attachmentIdParamSchema = z.object({
  attachmentId: z.string().min(1).max(128)
}).strict();

export type CreateUploadUrlRequest = z.infer<typeof createUploadUrlRequestSchema>;
export type CompleteAttachmentRequest = z.infer<typeof completeAttachmentRequestSchema>;
export type AttachmentIdParam = z.infer<typeof attachmentIdParamSchema>;
