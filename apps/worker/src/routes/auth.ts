import { Hono } from "hono";
import {
  guestLoginRequestSchema,
  loginRequestSchema,
  logoutRequestSchema,
  registerRequestSchema
} from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  insertDevice,
  insertIdentityKey,
  insertUser,
  selectUserByContactCode,
  selectUserByEmail
} from "../db/queries";
import { hashPassword, verifyPassword } from "../services/password";
import { createSession, revokeCurrentSession } from "../services/session";
import { verifyTurnstileIfRequired } from "../services/turnstile";
import { newContactCode, newDeviceId, newIdentityKeyId, newUserId } from "../utils/ids";
import { fail, HttpError, ok, readJson, readJsonOrEmptyObject } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const publicAuthRoutes = new Hono<AppEnv>();
export const protectedAuthRoutes = new Hono<AppEnv>();

const userResponse = (user: {
  id: string;
  email: string;
  display_name: string;
  contact_code?: string | null;
  is_guest?: number;
}) => ({
  id: user.id,
  email: user.email,
  displayName: user.display_name,
  contactCode: user.contact_code ?? null,
  isGuest: user.is_guest === 1
});

const allocateContactCode = async (db: D1Database) => {
  for (let attempt = 0; attempt < 8; attempt += 1) {
    const contactCode = newContactCode();
    const existing = await selectUserByContactCode(db, contactCode);
    if (!existing) {
      return contactCode;
    }
  }
  throw new HttpError(500, "CONTACT_CODE_UNAVAILABLE", "Could not allocate contact code.");
};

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
    const contactCode = await allocateContactCode(c.env.DB);

    await insertUser(c.env.DB, {
      id: userId,
      email: input.email,
      displayName: input.displayName,
      passwordHash: password.passwordHash,
      passwordSalt: password.passwordSalt,
      passwordAlgorithm: password.passwordAlgorithm,
      passwordParamsJson: password.passwordParamsJson,
      contactCode,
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
          displayName: input.displayName,
          contactCode,
          isGuest: false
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

publicAuthRoutes.post("/guest", async (c) => {
  const parsed = guestLoginRequestSchema.safeParse(await readJsonOrEmptyObject(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid guest request.");
  }

  const now = nowUnixMs();
  const userId = newUserId();
  const deviceId = newDeviceId();
  const contactCode = await allocateContactCode(c.env.DB);
  const email = `${contactCode.toLowerCase()}@guest.local.invalid`;
  const displayName = `Guest ${contactCode}`;
  const password = await hashPassword(crypto.randomUUID());

  await insertUser(c.env.DB, {
    id: userId,
    email,
    displayName,
    passwordHash: password.passwordHash,
    passwordSalt: password.passwordSalt,
    passwordAlgorithm: password.passwordAlgorithm,
    passwordParamsJson: password.passwordParamsJson,
    contactCode,
    isGuest: true,
    createdAt: now,
    updatedAt: now
  });

  await insertDevice(c.env.DB, {
    id: deviceId,
    userId,
    deviceName: parsed.data.deviceName,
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
        email,
        displayName,
        contactCode,
        isGuest: true
      },
      device: {
        id: deviceId,
        deviceName: parsed.data.deviceName
      }
    },
    201
  );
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
