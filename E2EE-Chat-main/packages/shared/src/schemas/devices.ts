import { z } from "zod";

export const createDeviceRequestSchema = z.object({
  deviceName: z.string().trim().min(1).max(80),
  platform: z.string().trim().max(40).optional(),
  publicIdentityKey: z.string().trim().min(1).max(4096).optional()
}).strict();

export const userIdParamSchema = z.object({
  userId: z.string().min(1).max(128)
}).strict();

export type CreateDeviceRequest = z.infer<typeof createDeviceRequestSchema>;
