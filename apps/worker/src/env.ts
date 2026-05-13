import type { Context } from "hono";
import type { ChatRoom } from "./durable-objects/chat-room";

export type Bindings = {
  DB: D1Database;
  ATTACHMENTS_BUCKET: R2Bucket;
  CHAT_ROOMS: DurableObjectNamespace<ChatRoom>;
  APP_ENV: string;
  ALLOWED_ORIGINS: string;
  COOKIE_SECURE: string;
  TURNSTILE_ENABLED: string;
  R2_BUCKET_NAME: string;
  R2_ACCOUNT_ID?: string;
  R2_ACCESS_KEY_ID?: string;
  R2_SECRET_ACCESS_KEY?: string;
  SESSION_TOKEN_SECRET: string;
  TURNSTILE_SECRET_KEY?: string;
};

export type AuthUser = {
  id: string;
  email: string;
  displayName: string;
  contactCode: string | null;
  isGuest: boolean;
  disabledAt: number | null;
};

export type AppVariables = {
  requestId: string;
  user: AuthUser;
  sessionId: string;
};

export type AppEnv = {
  Bindings: Bindings;
  Variables: AppVariables;
};

export type AppContext = Context<AppEnv>;
