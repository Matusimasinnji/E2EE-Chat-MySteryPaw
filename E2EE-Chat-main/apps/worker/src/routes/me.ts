import { Hono } from "hono";
import { uploadDeviceKeysRequestSchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  activateDeviceKeyVersion,
  deactivateActiveDeviceKeys,
  insertDevice,
  insertDeviceKeyVersion,
  listDevicesByUserId,
  selectDeviceForUser,
  selectDeviceKeyForUser
} from "../db/queries";
import { newDeviceId } from "../utils/ids";
import { assertNoSensitiveInputKeys, fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const meRoutes = new Hono<AppEnv>();

meRoutes.get("/", (c) =>
  ok(c, {
    user: c.get("user")
  })
);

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
      encryptionPublicKey: parsed.data.encryptionPublicKey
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
