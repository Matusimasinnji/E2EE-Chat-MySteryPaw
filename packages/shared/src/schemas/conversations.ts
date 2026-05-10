import { z } from "zod";

export const createConversationRequestSchema = z.object({
  title: z.string().trim().min(1).max(120).optional(),
  memberUserIds: z.array(z.string().min(1).max(128)).min(1).max(32)
}).strict();

export const conversationIdParamSchema = z.object({
  conversationId: z.string().min(1).max(128)
}).strict();

export type CreateConversationRequest = z.infer<typeof createConversationRequestSchema>;
