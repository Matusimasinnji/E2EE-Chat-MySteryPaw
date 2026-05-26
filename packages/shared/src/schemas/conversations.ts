import { z } from "zod";

const keyEnvelopeSchema = z
  .object({
    recipientUserId: z.string().min(1).max(128),
    recipientDeviceId: z.string().min(1).max(128),
    recipientKeyId: z.string().min(1).max(128).optional(),
    encryptedGroupKey: z.string().min(1).max(8192),
    algorithm: z.string().trim().min(1).max(120)
  })
  .strict();

export const createConversationRequestSchema = z
  .object({
    kind: z.enum(["direct", "group"]).optional(),
    title: z.string().trim().min(1).max(120).optional(),
    avatarUrl: z.string().trim().url().max(2048).optional(),
    memberUserIds: z.array(z.string().min(1).max(128)).min(1).max(64),
    initialKeyVersion: z.number().int().min(1).max(1_000_000).optional(),
    keyEnvelopes: z.array(keyEnvelopeSchema).max(512).optional()
  })
  .strict();

export const conversationIdParamSchema = z
  .object({
    conversationId: z.string().min(1).max(128)
  })
  .strict();

export const updateConversationRequestSchema = z
  .object({
    title: z.string().trim().min(1).max(120)
  })
  .strict();

export const conversationMemberParamSchema = z
  .object({
    conversationId: z.string().min(1).max(128),
    memberUserId: z.string().min(1).max(128)
  })
  .strict();

export const addConversationMemberRequestSchema = z
  .object({
    memberUserId: z.string().min(1).max(128),
    keyVersion: z.number().int().min(1).max(1_000_000),
    keyEnvelopes: z.array(keyEnvelopeSchema).min(1).max(512)
  })
  .strict();

export const removeConversationMemberRequestSchema = z
  .object({
    keyVersion: z.number().int().min(1).max(1_000_000),
    keyEnvelopes: z.array(keyEnvelopeSchema).min(1).max(512),
    keepHistory: z.boolean().optional()
  })
  .strict();

export const updateConversationSettingRequestSchema = z
  .object({
    allowRetainHistoryOnLeave: z.boolean().optional(),
    screenshotProtectionEnabled: z.boolean().optional(),
    approveDisableScreenshotProtection: z.boolean().optional(),
    rejectDisableScreenshotProtection: z.boolean().optional()
  })
  .strict();

export const transferConversationOwnerRequestSchema = z
  .object({
    newOwnerUserId: z.string().min(1).max(128),
    keyVersion: z.number().int().min(1).max(1_000_000).optional(),
    keyEnvelopes: z.array(keyEnvelopeSchema).max(512).optional()
  })
  .strict();

export const createConversationKeyVersionRequestSchema = z
  .object({
    keyVersion: z.number().int().min(1).max(1_000_000),
    senderDeviceId: z.string().min(1).max(128),
    reason: z.enum([
      "member_added",
      "member_removed",
      "member_left",
      "owner_transferred",
      "security_rotation"
    ]),
    keyEnvelopes: z.array(keyEnvelopeSchema).min(1).max(512)
  })
  .strict();

export const listConversationKeyEnvelopesQuerySchema = z
  .object({
    recipientDeviceId: z.string().min(1).max(128).optional(),
    sinceVersion: z.coerce.number().int().min(0).optional()
  })
  .strict();

export const createTemporaryRoomRequestSchema = z
  .object({
    title: z.string().trim().min(1).max(120).optional(),
    maxMembers: z.number().int().min(2).max(100).optional()
  })
  .strict();

export const joinTemporaryRoomRequestSchema = z
  .object({
    roomCode: z.string().trim().min(6).max(64)
  })
  .strict();

export type CreateConversationRequest = z.infer<typeof createConversationRequestSchema>;
export type CreateConversationKeyVersionRequest = z.infer<
  typeof createConversationKeyVersionRequestSchema
>;
