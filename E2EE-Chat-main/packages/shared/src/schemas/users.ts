import { z } from "zod";

export const searchUsersQuerySchema = z
  .object({
    email: z.string().trim().min(3).max(320).toLowerCase(),
    limit: z.coerce.number().int().min(1).max(10).optional()
  })
  .strict();

export type SearchUsersQuery = z.infer<typeof searchUsersQuerySchema>;
