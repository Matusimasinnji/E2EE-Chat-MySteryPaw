import { z } from "zod";

export const searchUsersQuerySchema = z
  .object({
    email: z.string().trim().min(3).max(320).toLowerCase(),
    limit: z.coerce.number().int().min(1).max(10).optional()
  })
  .strict();

export const resolveUserQuerySchema = z
  .object({
    kind: z.enum(["email", "contactCode"]),
    value: z.string().trim().min(3).max(320),
  })
  .strict()
  .transform((input) => ({
    kind: input.kind,
    value: input.kind === "email" ? input.value.toLowerCase() : input.value.toUpperCase()
  }));

export type SearchUsersQuery = z.infer<typeof searchUsersQuerySchema>;
export type ResolveUserQuery = z.infer<typeof resolveUserQuerySchema>;
