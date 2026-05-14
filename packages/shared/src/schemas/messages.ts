import { MAX_MESSAGE_CIPHERTEXT_BYTES } from "@e2ee-chat/config";
import { z } from "zod";

export const createMessageRequestSchema = z
  .object({
    conversationId: z.string().min(1).max(128),
    clientMessageId: z.string().trim().min(1).max(128).optional(),
    senderDeviceId: z.string().min(1).max(128),
    ciphertext: z.string().min(1).max(MAX_MESSAGE_CIPHERTEXT_BYTES),
    nonce: z.string().min(1).max(1024),
    headerJson: z.string().min(2).max(8192),
    keyVersion: z.number().int().min(0).max(1_000_000).optional()
  })
  .strict();

export const listMessagesQuerySchema = z
  .object({
    cursor: z.string().min(1).max(128).optional(),
    limit: z.coerce.number().int().min(1).max(100).optional()
  })
  .strict();

export const messageIdParamSchema = z
  .object({
    messageId: z.string().min(1).max(128)
  })
  .strict();

export type CreateMessageRequest = z.infer<typeof createMessageRequestSchema>;
export type MessageIdParam = z.infer<typeof messageIdParamSchema>;
