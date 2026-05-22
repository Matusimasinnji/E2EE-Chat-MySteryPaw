import { Hono } from "hono";
import { consumePrekeyRequestSchema, uploadPrekeysRequestSchema, userIdParamSchema } from "@e2ee-chat/shared";
import type { AppEnv } from "../env";
import {
  markPrekeyUsed,
  selectConsumablePrekey,
  selectDeviceForUser,
  selectPrekeysForUser
} from "../db/queries";
import { newPrekeyId } from "../utils/ids";
import { fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const keysRoutes = new Hono<AppEnv>();

keysRoutes.post("/prekeys", async (c) => {
  const parsed = uploadPrekeysRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid prekey request.");
  }

  const input = parsed.data;
  const user = c.get("user");
  const device = await selectDeviceForUser(c.env.DB, input.deviceId, user.id);
  if (!device) {
    return fail(c, 404, "DEVICE_NOT_FOUND", "Device was not found.");
  }

  const createdAt = nowUnixMs();
  await c.env.DB.batch(
    input.prekeys.map((prekey) =>
      c.env.DB
        .prepare("INSERT INTO prekeys (id, user_id, device_id, public_key, created_at) VALUES (?, ?, ?, ?, ?)")
        .bind(newPrekeyId(), user.id, input.deviceId, prekey.publicKey, createdAt)
    )
  );

  return ok(
    c,
    {
      inserted: input.prekeys.length
    },
    201
  );
});

keysRoutes.post("/prekeys/consume", async (c) => {
  const parsed = consumePrekeyRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid prekey consume request.");
  }
  const now = nowUnixMs();
  const prekey = await selectConsumablePrekey(
    c.env.DB,
    parsed.data.userId,
    parsed.data.deviceId
  );
  if (!prekey) {
    return fail(c, 404, "PREKEY_NOT_FOUND", "No unused prekey is available.");
  }
  await markPrekeyUsed(c.env.DB, prekey.id, now);
  return ok(c, {
    prekey: {
      id: prekey.id,
      userId: prekey.user_id,
      deviceId: prekey.device_id,
      publicKey: prekey.public_key,
      createdAt: prekey.created_at,
      usedAt: now
    }
  });
});

keysRoutes.get("/prekeys/:userId", async (c) => {
  if (c.env.APP_ENV !== "test") {
    return fail(c, 404, "NOT_FOUND", "Prekey bulk reads are disabled.");
  }
  const parsed = userIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid user id.");
  }

  const result = await selectPrekeysForUser(c.env.DB, parsed.data.userId);
  return ok(c, {
    prekeys: result.results.map((prekey) => ({
      id: prekey.id,
      userId: prekey.user_id,
      deviceId: prekey.device_id,
      publicKey: prekey.public_key,
      createdAt: prekey.created_at
    }))
  });
});
