import { Hono } from "hono";
import {
  createDeviceRequestSchema,
  searchUsersQuerySchema,
  userIdParamSchema
} from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import { insertDevice, listDevicesByUserId, searchUsersByEmail } from "../db/queries";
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

  const result = await searchUsersByEmail(
    c.env.DB,
    parsed.data.email,
    c.get("user").id,
    parsed.data.limit ?? 5
  );

  return ok(c, {
    users: result.results.map((user) => ({
      id: user.id,
      email: user.email,
      displayName: user.display_name
    }))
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
