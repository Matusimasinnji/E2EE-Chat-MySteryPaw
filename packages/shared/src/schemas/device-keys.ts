import { z } from "zod";

const publicKeySchema = z.string().trim().min(16).max(4096);
const keyIdSchema = z.string().trim().min(1).max(128);

export const uploadDeviceKeysRequestSchema = z
  .object({
    keyId: keyIdSchema,
    deviceId: keyIdSchema.optional(),
    identityPublicKey: publicKeySchema,
    identityAlgorithm: z.literal("Ed25519"),
    encryptionPublicKey: publicKeySchema,
    encryptionAlgorithm: z.literal("X25519"),
    publicFingerprint: z.string().trim().min(8).max(256),
    keySignature: z.string().trim().min(16).max(4096).optional(),
    createdAt: z.number().int().positive()
  })
  .strict();

export type UploadDeviceKeysRequest = z.infer<typeof uploadDeviceKeysRequestSchema>;
