import { z } from "zod";

export const uploadPrekeysRequestSchema = z.object({
  deviceId: z.string().min(1).max(128),
  prekeys: z.array(z.object({ publicKey: z.string().trim().min(1).max(4096) })).min(1).max(100)
}).strict();

export const consumePrekeyRequestSchema = z.object({
  userId: z.string().min(1).max(128),
  deviceId: z.string().min(1).max(128)
}).strict();

export type UploadPrekeysRequest = z.infer<typeof uploadPrekeysRequestSchema>;
export type ConsumePrekeyRequest = z.infer<typeof consumePrekeyRequestSchema>;
