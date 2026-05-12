import { z } from "zod";

const emailSchema = z.string().trim().email().max(320).toLowerCase();
const passwordSchema = z.string().min(8).max(256);
const turnstileTokenSchema = z.string().min(1).max(4096).optional();

export const registerRequestSchema = z.object({
  email: emailSchema,
  displayName: z.string().trim().min(1).max(80),
  deviceName: z.string().trim().min(1).max(80).default("Primary device"),
  password: passwordSchema,
  turnstileToken: turnstileTokenSchema
}).strict();

export const loginRequestSchema = z.object({
  email: emailSchema,
  password: passwordSchema,
  turnstileToken: turnstileTokenSchema
}).strict();

export const logoutRequestSchema = z.object({}).strict();
export const guestLoginRequestSchema = z
  .object({
    deviceName: z.string().trim().min(1).max(80).default("Guest device")
  })
  .strict();

export type RegisterRequest = z.infer<typeof registerRequestSchema>;
export type LoginRequest = z.infer<typeof loginRequestSchema>;
export type LogoutRequest = z.infer<typeof logoutRequestSchema>;
export type GuestLoginRequest = z.infer<typeof guestLoginRequestSchema>;
