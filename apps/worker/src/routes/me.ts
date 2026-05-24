import { Hono } from "hono";
import {
  updateEmailRequestSchema,
  updatePasswordRequestSchema,
  updateProfileRequestSchema,
  uploadDeviceKeysRequestSchema
} from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  activateDeviceKeyVersion,
  deactivateActiveDeviceKeys,
  insertDevice,
  insertDeviceKeyVersion,
  listDevicesByUserId,
  selectUserByEmail,
  selectUserById,
  selectDeviceForUser,
  selectDeviceKeyForUser,
  updateUserDisplayName,
  updateUserEmail,
  updateUserPassword
} from "../db/queries";
import { newDeviceId } from "../utils/ids";
import { assertNoSensitiveInputKeys, fail, ok, readJson } from "../utils/json";
import { hashPassword, verifyPassword } from "../services/password";
import { nowUnixMs } from "../utils/time";

export const meRoutes = new Hono<AppEnv>();

meRoutes.get("/", (c) =>
  ok(c, {
    user: c.get("user")
  })
);

const userResponse = (user: {
  id: string;
  email: string;
  display_name: string;
  contact_code: string | null;
  is_guest: number;
}) => ({
  id: user.id,
  email: user.email,
  displayName: user.display_name,
  contactCode: user.contact_code,
  isGuest: user.is_guest === 1
});

meRoutes.patch("/profile", async (c) => {
  const parsed = updateProfileRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid profile request.");
  }

  const userId = c.get("user").id;
  await updateUserDisplayName(c.env.DB, userId, parsed.data.displayName, nowUnixMs());
  const user = await selectUserById(c.env.DB, userId);
  if (!user) {
    return fail(c, 404, "USER_NOT_FOUND", "User was not found.");
  }
  return ok(c, { user: userResponse(user) });
});

meRoutes.patch("/email", async (c) => {
  const parsed = updateEmailRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid email update request.");
  }

  const userId = c.get("user").id;
  const current = await selectUserById(c.env.DB, userId);
  if (!current) {
    return fail(c, 404, "USER_NOT_FOUND", "User was not found.");
  }
  const passwordValid = await verifyPassword(parsed.data.currentPassword, {
    passwordHash: current.password_hash,
    passwordSalt: current.password_salt,
    passwordAlgorithm: current.password_algorithm,
    passwordParamsJson: current.password_params_json
  });
  if (!passwordValid) {
    return fail(c, 401, "INVALID_CREDENTIALS", "Invalid password.");
  }
  const existing = await selectUserByEmail(c.env.DB, parsed.data.email);
  if (existing && existing.id !== userId) {
    return fail(c, 409, "EMAIL_EXISTS", "Email is already registered.");
  }

  await updateUserEmail(c.env.DB, userId, parsed.data.email, nowUnixMs());
  const user = await selectUserById(c.env.DB, userId);
  if (!user) {
    return fail(c, 404, "USER_NOT_FOUND", "User was not found.");
  }
  return ok(c, { user: userResponse(user) });
});

meRoutes.patch("/password", async (c) => {
  const parsed = updatePasswordRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid password update request.");
  }

  const userId = c.get("user").id;
  const current = await selectUserById(c.env.DB, userId);
  if (!current) {
    return fail(c, 404, "USER_NOT_FOUND", "User was not found.");
  }
  const passwordValid = await verifyPassword(parsed.data.currentPassword, {
    passwordHash: current.password_hash,
    passwordSalt: current.password_salt,
    passwordAlgorithm: current.password_algorithm,
    passwordParamsJson: current.password_params_json
  });
  if (!passwordValid) {
    return fail(c, 401, "INVALID_CREDENTIALS", "Invalid password.");
  }

  const password = await hashPassword(parsed.data.nextPassword);
  await updateUserPassword(c.env.DB, userId, password, nowUnixMs());
  return ok(c, { updated: true });
});

meRoutes.get("/devices", async (c) => {
  const result = await listDevicesByUserId(c.env.DB, c.get("user").id);
  return ok(c, {
    devices: result.results.map((device) => ({
      id: device.id,
      deviceName: device.device_name,
      platform: device.platform,
      publicIdentityKey: device.public_identity_key,
      createdAt: device.created_at
    }))
  });
});

meRoutes.post("/device-keys", async (c) => {
  const body = await readJson(c);
  assertNoSensitiveInputKeys(body);

  const parsed = uploadDeviceKeysRequestSchema.safeParse(body);
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid device keys request.");
  }

  const user = c.get("user");
  const now = nowUnixMs();
  const existingKey = await selectDeviceKeyForUser(c.env.DB, parsed.data.keyId, user.id);
  let deviceId = parsed.data.deviceId ?? existingKey?.device_id;

  if (deviceId) {
    const device = await selectDeviceForUser(c.env.DB, deviceId, user.id);
    if (!device) {
      return fail(c, 404, "DEVICE_NOT_FOUND", "Device was not found.");
    }
  } else {
    deviceId = newDeviceId();
    await insertDevice(c.env.DB, {
      id: deviceId,
      userId: user.id,
      deviceName: "E2EE MVP device",
      platform: "flutter",
      publicIdentityKey: parsed.data.identityPublicKey,
      createdAt: now
    });
  }

  if (existingKey && existingKey.device_id !== deviceId) {
    return fail(c, 409, "DEVICE_KEY_CONFLICT", "Device key id belongs to another device.");
  }
  if (
    existingKey &&
    (existingKey.identity_public_key !== parsed.data.identityPublicKey ||
      existingKey.encryption_public_key !== parsed.data.encryptionPublicKey)
  ) {
    return fail(c, 409, "DEVICE_KEY_CONFLICT", "Device key id already exists.");
  }

  await deactivateActiveDeviceKeys(c.env.DB, deviceId, now);
  if (existingKey) {
    await activateDeviceKeyVersion(c.env.DB, {
      id: parsed.data.keyId,
      deviceId,
      userId: user.id,
      identityPublicKey: parsed.data.identityPublicKey,
      encryptionPublicKey: parsed.data.encryptionPublicKey,
      publicFingerprint: parsed.data.publicFingerprint,
      keySignature: parsed.data.keySignature ?? null,
      createdAt: parsed.data.createdAt
    });
  } else {
    await insertDeviceKeyVersion(c.env.DB, {
      id: parsed.data.keyId,
      deviceId,
      userId: user.id,
      identityPublicKey: parsed.data.identityPublicKey,
      identityAlgorithm: parsed.data.identityAlgorithm,
      encryptionPublicKey: parsed.data.encryptionPublicKey,
      encryptionAlgorithm: parsed.data.encryptionAlgorithm,
      publicFingerprint: parsed.data.publicFingerprint,
      keySignature: parsed.data.keySignature ?? null,
      createdAt: parsed.data.createdAt
    });
  }

  return ok(
    c,
    {
      device: {
        id: deviceId,
        keyId: parsed.data.keyId,
        publicFingerprint: parsed.data.publicFingerprint,
        identityAlgorithm: parsed.data.identityAlgorithm,
        encryptionAlgorithm: parsed.data.encryptionAlgorithm,
        uploadedAt: now
      }
    },
    201
  );
});
