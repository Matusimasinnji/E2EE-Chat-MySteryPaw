import { Hono } from "hono";
import { loginRequestSchema, logoutRequestSchema, registerRequestSchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import { insertDevice, insertIdentityKey, insertUser, selectUserByEmail } from "../db/queries";
import { hashPassword, verifyPassword } from "../services/password";
import { createSession, revokeCurrentSession } from "../services/session";
import { verifyTurnstileIfRequired } from "../services/turnstile";
import { newDeviceId, newIdentityKeyId, newUserId } from "../utils/ids";
import { fail, HttpError, ok, readJson, readJsonOrEmptyObject } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const publicAuthRoutes = new Hono<AppEnv>();
export const protectedAuthRoutes = new Hono<AppEnv>();

const userResponse = (user: { id: string; email: string; display_name: string }) => ({
  id: user.id,
  email: user.email,
  displayName: user.display_name
});

publicAuthRoutes.post("/register", async (c) => {
  try {
    const parsed = registerRequestSchema.safeParse(await readJson(c));
    if (!parsed.success) {
      return fail(c, 422, "VALIDATION_ERROR", "Invalid registration request.");
    }

    const input = parsed.data;
    await verifyTurnstileIfRequired(c, input.turnstileToken);

    const existing = await selectUserByEmail(c.env.DB, input.email);
    if (existing) {
      return fail(c, 409, "EMAIL_ALREADY_REGISTERED", "Email is already registered.");
    }

    const password = await hashPassword(input.password);
    const now = nowUnixMs();
    const userId = newUserId();
    const deviceId = newDeviceId();

    await insertUser(c.env.DB, {
      id: userId,
      email: input.email,
      displayName: input.displayName,
      passwordHash: password.passwordHash,
      passwordSalt: password.passwordSalt,
      passwordAlgorithm: password.passwordAlgorithm,
      passwordParamsJson: password.passwordParamsJson,
      createdAt: now,
      updatedAt: now
    });

    await insertDevice(c.env.DB, {
      id: deviceId,
      userId,
      deviceName: input.deviceName,
      platform: null,
      publicIdentityKey: null,
      createdAt: now
    });

    await createSession(c, userId);

    return ok(
      c,
      {
        user: {
          id: userId,
          email: input.email,
          displayName: input.displayName
        },
        device: {
          id: deviceId,
          deviceName: input.deviceName
        }
      },
      201
    );
  } catch (error) {
    if (error instanceof HttpError && error.status !== 500) {
      throw error;
    }
    throw new HttpError(500, "INTERNAL_ERROR", "An unexpected error occurred.");
  }
});

publicAuthRoutes.post("/login", async (c) => {
  const parsed = loginRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid login request.");
  }

  const input = parsed.data;
  await verifyTurnstileIfRequired(c, input.turnstileToken);

  const user = await selectUserByEmail(c.env.DB, input.email);
  if (!user || user.disabled_at !== null) {
    return fail(c, 401, "INVALID_CREDENTIALS", "Invalid email or password.");
  }

  const passwordValid = await verifyPassword(input.password, {
    passwordHash: user.password_hash,
    passwordSalt: user.password_salt,
    passwordAlgorithm: user.password_algorithm,
    passwordParamsJson: user.password_params_json
  });

  if (!passwordValid) {
    return fail(c, 401, "INVALID_CREDENTIALS", "Invalid email or password.");
  }

  await createSession(c, user.id);

  return ok(c, {
    user: userResponse(user)
  });
});

protectedAuthRoutes.post("/logout", async (c) => {
  const parsed = logoutRequestSchema.safeParse(await readJsonOrEmptyObject(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid logout request.");
  }

  await revokeCurrentSession(c);
  return ok(c, { loggedOut: true });
});

export const createIdentityKeyForDevice = async (
  db: D1Database,
  userId: string,
  deviceId: string,
  publicIdentityKey: string,
  createdAt: number
) =>
  insertIdentityKey(db, {
    id: newIdentityKeyId(),
    userId,
    deviceId,
    publicKey: publicIdentityKey,
    createdAt
  });
