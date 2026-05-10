import { Hono } from "hono";
import { conversationIdParamSchema, createConversationRequestSchema } from "@e2ee-chat/shared";
import { DEFAULT_PAGE_SIZE } from "@e2ee-chat/config";
import type { AppEnv } from "../env";
import {
  insertConversation,
  insertConversationMember,
  listMemberDeviceKeysForConversation,
  listConversationsForUser,
  selectConversationForUser
} from "../db/queries";
import { newConversationId } from "../utils/ids";
import { fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const conversationsRoutes = new Hono<AppEnv>();

const toConversation = (conversation: {
  id: string;
  title: string | null;
  created_by_user_id: string;
  created_at: number;
  updated_at: number;
}) => ({
  id: conversation.id,
  title: conversation.title,
  createdByUserId: conversation.created_by_user_id,
  createdAt: conversation.created_at,
  updatedAt: conversation.updated_at
});

conversationsRoutes.post("/", async (c) => {
  const parsed = createConversationRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation request.");
  }

  const user = c.get("user");
  const now = nowUnixMs();
  const conversationId = newConversationId();
  const memberUserIds = Array.from(new Set([user.id, ...parsed.data.memberUserIds]));

  await insertConversation(c.env.DB, {
    id: conversationId,
    title: parsed.data.title ?? null,
    created_by_user_id: user.id,
    created_at: now,
    updated_at: now,
    deleted_at: null
  });

  for (const memberUserId of memberUserIds) {
    await insertConversationMember(c.env.DB, {
      conversationId,
      userId: memberUserId,
      role: memberUserId === user.id ? "owner" : "member",
      createdAt: now
    });
  }

  return ok(
    c,
    {
      conversation: {
        id: conversationId,
        title: parsed.data.title ?? null,
        memberUserIds,
        createdAt: now,
        updatedAt: now
      }
    },
    201
  );
});

conversationsRoutes.get("/", async (c) => {
  const result = await listConversationsForUser(c.env.DB, c.get("user").id, DEFAULT_PAGE_SIZE);
  return ok(c, {
    conversations: result.results.map(toConversation)
  });
});

conversationsRoutes.get("/:conversationId", async (c) => {
  const parsed = conversationIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectConversationForUser(
    c.env.DB,
    parsed.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  return ok(c, {
    conversation: toConversation(conversation)
  });
});

conversationsRoutes.get("/:conversationId/member-keys", async (c) => {
  const parsed = conversationIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectConversationForUser(
    c.env.DB,
    parsed.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }

  const result = await listMemberDeviceKeysForConversation(c.env.DB, parsed.data.conversationId);
  const members = new Map<
    string,
    {
      userId: string;
      displayName: string;
      devices: Array<{
        keyId: string;
        deviceId: string;
        identityPublicKey: string;
        identityAlgorithm: string;
        encryptionPublicKey: string;
        encryptionAlgorithm: string;
        publicFingerprint: string;
        isActive: boolean;
      }>;
    }
  >();

  for (const row of result.results) {
    const member = members.get(row.user_id) ?? {
      userId: row.user_id,
      displayName: row.display_name,
      devices: []
    };
    member.devices.push({
      keyId: row.key_id,
      deviceId: row.device_id,
      identityPublicKey: row.identity_public_key,
      identityAlgorithm: row.identity_algorithm,
      encryptionPublicKey: row.encryption_public_key,
      encryptionAlgorithm: row.encryption_algorithm,
      publicFingerprint: row.public_fingerprint,
      isActive: row.is_active === 1
    });
    members.set(row.user_id, member);
  }

  return ok(c, {
    members: Array.from(members.values())
  });
});
