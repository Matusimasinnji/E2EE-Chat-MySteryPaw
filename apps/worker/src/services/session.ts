import { deleteCookie, setCookie } from "hono/cookie";
import { SESSION_COOKIE_NAME } from "@e2ee-chat/config";
import type { AppContext, AuthUser, Bindings } from "../env";
import { insertSession, revokeSession, selectActiveSessionByTokenHash } from "../db/queries";
import { newSessionId } from "../utils/ids";
import { daysFromNowMs, nowUnixMs } from "../utils/time";
import { hmacSha256Base64Url, randomBase64Url } from "./crypto-safe";

const SESSION_DAYS = 30;

const cookieSecure = (env: Bindings) => env.COOKIE_SECURE === "true";
const sessionCookieOptions = (env: Bindings) =>
  ({
    httpOnly: true,
    sameSite: cookieSecure(env) ? "None" : "Lax",
    secure: cookieSecure(env),
    path: "/"
  }) as const;

const hashMaybe = async (secret: string, value: string | null): Promise<string | null> => {
  if (!value) {
    return null;
  }
  return hmacSha256Base64Url(secret, value);
};

export const hashSessionToken = (env: Bindings, token: string) =>
  hmacSha256Base64Url(env.SESSION_TOKEN_SECRET, token);

const readCookieValue = (cookieHeader: string | undefined, name: string): string | null => {
  if (!cookieHeader) {
    return null;
  }

  for (const part of cookieHeader.split(";")) {
    const [rawKey, ...rawValue] = part.trim().split("=");
    if (rawKey === name) {
      return rawValue.join("=") || null;
    }
  }

  return null;
};

export const setSessionCookie = (c: AppContext, token: string, expiresAt: number) => {
  setCookie(c, SESSION_COOKIE_NAME, token, {
    ...sessionCookieOptions(c.env),
    expires: new Date(expiresAt)
  });
};

export const clearSessionCookie = (c: AppContext) => {
  deleteCookie(c, SESSION_COOKIE_NAME, {
    ...sessionCookieOptions(c.env)
  });
};

export const createSession = async (c: AppContext, userId: string) => {
  const token = randomBase64Url(32);
  const tokenHash = await hashSessionToken(c.env, token);
  const now = nowUnixMs();
  const expiresAt = daysFromNowMs(SESSION_DAYS);
  const sessionId = newSessionId();
  const userAgentHash = await hashMaybe(
    c.env.SESSION_TOKEN_SECRET,
    c.req.header("User-Agent") ?? null
  );
  const ipHash = await hashMaybe(
    c.env.SESSION_TOKEN_SECRET,
    c.req.header("CF-Connecting-IP") ?? null
  );

  await insertSession(c.env.DB, {
    id: sessionId,
    userId,
    tokenHash,
    userAgentHash,
    ipHash,
    createdAt: now,
    expiresAt
  });

  setSessionCookie(c, token, expiresAt);
  return { sessionId, expiresAt };
};

export const readCurrentSession = async (
  env: Bindings,
  cookieHeader: string | undefined,
  fallbackToken?: string | null
): Promise<{ sessionId: string; user: AuthUser } | null> => {
  const token = readCookieValue(cookieHeader, SESSION_COOKIE_NAME) ?? fallbackToken;
  if (!token) {
    return null;
  }

  const tokenHash = await hashSessionToken(env, token);
  const session = await selectActiveSessionByTokenHash(env.DB, tokenHash, nowUnixMs());
  if (!session || session.disabled_at !== null) {
    return null;
  }

  return {
    sessionId: session.session_id,
    user: {
      id: session.user_id,
      email: session.email,
      displayName: session.display_name,
      contactCode: session.contact_code,
      isGuest: session.is_guest === 1,
      disabledAt: session.disabled_at
    }
  };
};

export const revokeCurrentSession = async (c: AppContext) => {
  await revokeSession(c.env.DB, c.get("sessionId"), nowUnixMs());
  clearSessionCookie(c);
};
