import { z } from "zod";

export const searchUsersQuerySchema = z
  .object({
    contactCode: z.string().trim().min(3).max(64).toUpperCase().optional(),
    email: z.string().trim().min(3).max(320).toLowerCase().optional(),
    limit: z.coerce.number().int().min(1).max(10).optional()
  })
  .strict()
  .refine((input) => input.contactCode != null || input.email != null);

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

export const updateProfileRequestSchema = z
  .object({
    displayName: z.string().trim().min(1).max(80)
  })
  .strict();

export const updateEmailRequestSchema = z
  .object({
    email: z.string().trim().email().max(320).toLowerCase(),
    currentPassword: z.string().min(8).max(256)
  })
  .strict();

export const updatePasswordRequestSchema = z
  .object({
    currentPassword: z.string().min(8).max(256),
    nextPassword: z.string().min(8).max(256)
  })
  .strict();

export type SearchUsersQuery = z.infer<typeof searchUsersQuerySchema>;
export type ResolveUserQuery = z.infer<typeof resolveUserQuerySchema>;
export type UpdateProfileRequest = z.infer<typeof updateProfileRequestSchema>;
export type UpdateEmailRequest = z.infer<typeof updateEmailRequestSchema>;
export type UpdatePasswordRequest = z.infer<typeof updatePasswordRequestSchema>;
