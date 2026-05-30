import { Hono } from "hono";
import {
  createDeviceRequestSchema,
  resolveUserQuerySchema,
  searchUsersQuerySchema,
  userIdParamSchema
} from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  insertDevice,
  listActiveDeviceKeysForUsers,
  listDevicesByUserId,
  searchUsersByEmail,
  selectUserByContactCode,
  selectUserByEmail
} from "../db/queries";
import { createIdentityKeyForDevice } from "./auth";
import { newDeviceId } from "../utils/ids";
import { fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const devicesRoutes = new Hono<AppEnv>();
export const publicDeviceRoutes = new Hono<AppEnv>();

devicesRoutes.post("/", async (c) => {
  const parsed = createDeviceRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid device request.");
  }

  const input = parsed.data;
  const user = c.get("user");
  const now = nowUnixMs();
  const deviceId = newDeviceId();

  await insertDevice(c.env.DB, {
    id: deviceId,
    userId: user.id,
    deviceName: input.deviceName,
    platform: input.platform ?? null,
    publicIdentityKey: input.publicIdentityKey ?? null,
    createdAt: now
  });

  if (input.publicIdentityKey) {
    await createIdentityKeyForDevice(c.env.DB, user.id, deviceId, input.publicIdentityKey, now);
  }

  return ok(
    c,
    {
      device: {
        id: deviceId,
        deviceName: input.deviceName,
        platform: input.platform ?? null
      }
    },
    201
  );
});

publicDeviceRoutes.get("/search", async (c) => {
  const parsed = searchUsersQuerySchema.safeParse(c.req.query());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid user search request.");
  }

  const users: Array<{
    id: string;
    email: string;
    display_name: string;
    contact_code: string | null;
    is_guest: number;
    disabled_at?: number | null;
  }> = [];
  if (parsed.data.contactCode != null) {
    const user = await selectUserByContactCode(c.env.DB, parsed.data.contactCode);
    if (user && user.id !== c.get("user").id && user.disabled_at === null) {
      users.push(user);
    }
  } else if (parsed.data.email != null && c.env.APP_ENV === "test") {
    const result = await searchUsersByEmail(
      c.env.DB,
      parsed.data.email,
      c.get("user").id,
      parsed.data.limit ?? 5
    );
    users.push(...result.results);
  }

  return ok(c, {
    users: users.slice(0, parsed.data.limit ?? 5).map((user) => ({
      id: user.id,
      ...(c.env.APP_ENV === "test" ? { email: user.email } : {}),
      displayName: user.display_name,
      contactCode: user.contact_code,
      isGuest: user.is_guest === 1
    }))
  });
});

publicDeviceRoutes.get("/resolve", async (c) => {
  const parsed = resolveUserQuerySchema.safeParse(c.req.query());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid user resolve request.");
  }

  const user =
    parsed.data.kind === "email"
      ? await selectUserByEmail(c.env.DB, parsed.data.value)
      : await selectUserByContactCode(c.env.DB, parsed.data.value);

  if (!user || user.disabled_at !== null || user.id === c.get("user").id) {
    return fail(c, 404, "USER_NOT_FOUND", "User was not found.");
  }

  return ok(c, {
    user: {
      id: user.id,
      ...(c.env.APP_ENV === "test" ? { email: user.email } : {}),
      displayName: user.display_name,
      contactCode: user.contact_code,
      isGuest: user.is_guest === 1
    }
  });
});

publicDeviceRoutes.get("/:userId/devices/public", async (c) => {
  const parsed = userIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid user id.");
  }

  const result = await listDevicesByUserId(c.env.DB, parsed.data.userId);
  return ok(c, {
    devices: result.results.map((device) => ({
      id: device.id,
      userId: device.user_id,
      deviceName: device.device_name,
      platform: device.platform,
      publicIdentityKey: device.public_identity_key,
      createdAt: device.created_at
    }))
  });
});

publicDeviceRoutes.get("/:userId/device-keys/public", async (c) => {
  const parsed = userIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid user id.");
  }

  const result = await listActiveDeviceKeysForUsers(c.env.DB, [parsed.data.userId]);
  return ok(c, {
    userId: parsed.data.userId,
    deviceKeys: result.results.map((key) => ({
      userId: key.user_id,
      deviceId: key.device_id,
      keyId: key.key_id,
      identityPublicKey: key.identity_public_key,
      identityAlgorithm: key.identity_algorithm,
      encryptionPublicKey: key.encryption_public_key,
      encryptionAlgorithm: key.encryption_algorithm,
      publicFingerprint: key.public_fingerprint,
      keySignature: key.key_signature ?? null,
      createdAt: key.created_at
    }))
  });
});
