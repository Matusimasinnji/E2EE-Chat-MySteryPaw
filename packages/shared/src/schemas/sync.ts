import { z } from "zod";

export const syncQuerySchema = z
  .object({
    since: z.coerce.number().int().min(0).optional(),
    limit: z.coerce.number().int().min(1).max(100).optional()
  })
  .strict();

export type SyncQuery = z.infer<typeof syncQuerySchema>;
