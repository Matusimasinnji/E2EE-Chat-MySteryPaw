import { Hono } from "hono";
import {
  addConversationMemberRequestSchema,
  conversationIdParamSchema,
  conversationMemberParamSchema,
  createConversationKeyVersionRequestSchema,
  createConversationRequestSchema,
  createTemporaryRoomRequestSchema,
  joinTemporaryRoomRequestSchema,
  listConversationKeyEnvelopesQuerySchema,
  removeConversationMemberRequestSchema,
  transferConversationOwnerRequestSchema,
  updateConversationRequestSchema,
  updateConversationSettingRequestSchema
} from "@e2ee-chat/shared";
import { DEFAULT_PAGE_SIZE } from "@e2ee-chat/config";
import type { AppEnv } from "../env";
import {
  countActiveConversationMembers,
  insertConversation,
  insertConversationEvent,
  insertConversationKeyEnvelope,
  insertConversationKeyVersion,
  insertConversationMember,
  insertTemporaryRoom,
  listConversationEventsForUser,
  listConversationKeyEnvelopesForUser,
  listConversationMembers,
  listActiveDeviceKeysForUsers,
  listMemberDeviceKeysForConversation,
  listConversationsForUser,
  selectConversationForUser,
  selectActiveConversationForUser,
  selectConversationMember,
  selectConversationMemberIncludingRetained,
  listConversationMembersIncludingRetained,
  selectDeviceForUser,
  selectOpenTemporaryRoomByCodeHash,
  updateConversationCurrentKeyVersion,
  updateConversationDeletedAt,
  updateConversationMemberRemovedAt,
  updateConversationMemberRetainHistory,
  updateConversationMemberRole,
  updateConversationAllowRetainHistory,
  updateConversationScreenshotProtection,
  updateConversationTitle,
  upsertScreenshotDisableApproval,
  selectScreenshotDisableApproval,
  deleteScreenshotDisableApproval
} from "../db/queries";
import { hmacSha256Base64Url } from "../services/crypto-safe";
import { broadcastConversationEvent } from "../services/ws-events";
import { newConversationEventId, newConversationId, newKeyEnvelopeId } from "../utils/ids";
import { fail, ok, readJson } from "../utils/json";
import { nowUnixMs } from "../utils/time";

export const conversationsRoutes = new Hono<AppEnv>();

const TEMPORARY_ROOM_TTL_MS = 30 * 60 * 1000;
const temporaryRoomAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

const toConversation = (conversation: {
  id: string;
  title: string | null;
  avatar_url?: string | null;
  kind?: string;
  current_key_version?: number | null;
  created_by_user_id: string;
  created_at: number;
  updated_at: number;
}) => ({
  id: conversation.id,
  title: conversation.title,
  avatarUrl: conversation.avatar_url ?? null,
  kind: conversation.kind ?? "direct",
  currentKeyVersion: conversation.current_key_version ?? null,
  createdByUserId: conversation.created_by_user_id,
  createdAt: conversation.created_at,
  updatedAt: conversation.updated_at
});

const toKeyEnvelope = (envelope: {
  id: string;
  conversation_id: string;
  key_version: number;
  recipient_user_id: string;
  recipient_device_id: string;
  recipient_key_id: string | null;
  sender_user_id: string;
  sender_device_id: string | null;
  encrypted_group_key: string;
  algorithm: string;
  created_at: number;
}) => ({
  id: envelope.id,
  conversationId: envelope.conversation_id,
  keyVersion: envelope.key_version,
  recipientUserId: envelope.recipient_user_id,
  recipientDeviceId: envelope.recipient_device_id,
  recipientKeyId: envelope.recipient_key_id,
  senderUserId: envelope.sender_user_id,
  senderDeviceId: envelope.sender_device_id,
  encryptedGroupKey: envelope.encrypted_group_key,
  algorithm: envelope.algorithm,
  createdAt: envelope.created_at
});

const toEvent = (event: {
  id: string;
  conversation_id: string;
  actor_user_id: string | null;
  event_type: string;
  target_user_id: string | null;
  key_version: number | null;
  created_at: number;
}) => ({
  id: event.id,
  conversationId: event.conversation_id,
  actorUserId: event.actor_user_id,
  eventType: event.event_type,
  targetUserId: event.target_user_id,
  keyVersion: event.key_version,
  createdAt: event.created_at
});

const canManageMembers = (role: string) => role === "owner" || role === "admin";

const isMissingScreenshotApprovalTableError = (error: unknown) => {
  if (!(error instanceof Error)) return false;
  const msg = error.message.toLowerCase();
  return msg.includes("screenshot_disable_approvals") &&
    (msg.includes("no such table") || msg.includes("does not exist"));
};

const createRoomCode = () => {
  const bytes = new Uint8Array(10);
  crypto.getRandomValues(bytes);
  return Array.from(
    bytes,
    (byte) => temporaryRoomAlphabet[byte % temporaryRoomAlphabet.length]
  ).join("");
};

const roomCodeHash = (secret: string, roomCode: string) =>
  hmacSha256Base64Url(secret, `temporary-room:${roomCode.trim().toUpperCase()}`);

type KeyEnvelopeInput = {
  recipientUserId: string;
  recipientDeviceId: string;
  recipientKeyId?: string | undefined;
  encryptedGroupKey: string;
  algorithm: string;
};

const eventStatement = (
  db: D1Database,
  event: {
    id: string;
    conversationId: string;
    actorUserId: string | null;
    eventType: string;
    targetUserId: string | null;
    keyVersion: number | null;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO conversation_events (
        id, conversation_id, actor_user_id, event_type, target_user_id, key_version, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      event.id,
      event.conversationId,
      event.actorUserId,
      event.eventType,
      event.targetUserId,
      event.keyVersion,
      event.createdAt
    );

const keyVersionStatements = (
  db: D1Database,
  input: {
    conversationId: string;
    keyVersion: number;
    actorUserId: string;
    senderDeviceId: string | null;
    reason: string;
    createdAt: number;
    envelopes: KeyEnvelopeInput[];
  }
) => [
  db
    .prepare(
      `INSERT INTO conversation_key_versions (
        conversation_id, version, created_by_user_id, created_by_device_id, reason, created_at
      ) VALUES (?, ?, ?, ?, ?, ?)`
    )
    .bind(
      input.conversationId,
      input.keyVersion,
      input.actorUserId,
      input.senderDeviceId,
      input.reason,
      input.createdAt
    ),
  ...input.envelopes.map((envelope) =>
    db
      .prepare(
        `INSERT INTO conversation_key_envelopes (
          id, conversation_id, key_version, recipient_user_id, recipient_device_id,
          recipient_key_id, sender_user_id, sender_device_id, encrypted_group_key,
          algorithm, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(
        newKeyEnvelopeId(),
        input.conversationId,
        input.keyVersion,
        envelope.recipientUserId,
        envelope.recipientDeviceId,
        envelope.recipientKeyId ?? null,
        input.actorUserId,
        input.senderDeviceId,
        envelope.encryptedGroupKey,
        envelope.algorithm,
        input.createdAt
      )
  ),
  db
    .prepare(
      `UPDATE conversations
      SET current_key_version = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(input.keyVersion, input.createdAt, input.conversationId)
];

const assertKeyEnvelopeRecipients = async (
  db: D1Database,
  envelopes: KeyEnvelopeInput[],
  expectedUserIds: string[]
) => {
  const expectedKeys = await listActiveDeviceKeysForUsers(db, expectedUserIds);
  const expected = new Set(
    expectedKeys.results.map((key) => `${key.user_id}:${key.device_id}:${key.key_id}`)
  );
  if (expected.size === 0) {
    return true;
  }
  const actual = new Set<string>();
  for (const envelope of envelopes) {
    const recipientKey = `${envelope.recipientUserId}:${envelope.recipientDeviceId}:${
      envelope.recipientKeyId ?? ""
    }`;
    if (!expected.has(recipientKey)) {
      return false;
    }
    actual.add(recipientKey);
  }
  for (const recipientKey of expected) {
    if (!actual.has(recipientKey)) {
      return false;
    }
  }
  return true;
};

const addEvent = async (
  env: AppEnv["Bindings"],
  db: D1Database,
  event: {
    conversationId: string;
    actorUserId: string | null;
    eventType: string;
    targetUserId: string | null;
    keyVersion: number | null;
    createdAt: number;
  }
) => {
  const id = newConversationEventId();
  await insertConversationEvent(db, {
    id,
    conversation_id: event.conversationId,
    actor_user_id: event.actorUserId,
    event_type: event.eventType,
    target_user_id: event.targetUserId,
    key_version: event.keyVersion,
    created_at: event.createdAt
  });
  await broadcastConversationEvent(env, {
    type: event.eventType,
    conversationId: event.conversationId,
    eventId: id,
    timestamp: event.createdAt
  });
};

const persistKeyVersion = async (
  db: D1Database,
  input: {
    conversationId: string;
    keyVersion: number;
    actorUserId: string;
    senderDeviceId: string | null;
    reason: string;
    currentKeyVersion: number | null;
    createdAt: number;
    envelopes: Array<{
      recipientUserId: string;
      recipientDeviceId: string;
      recipientKeyId?: string | undefined;
      encryptedGroupKey: string;
      algorithm: string;
    }>;
  }
) => {
  if (input.keyVersion <= (input.currentKeyVersion ?? 0)) {
    return false;
  }
  await db.batch(keyVersionStatements(db, input));
  return true;
};

conversationsRoutes.post("/", async (c) => {
  const parsed = createConversationRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation request.");
  }

  const user = c.get("user");
  const now = nowUnixMs();
  const conversationId = newConversationId();
  const memberUserIds = Array.from(new Set([user.id, ...parsed.data.memberUserIds]));
  const kind = parsed.data.kind ?? (memberUserIds.length > 2 ? "group" : "direct");
  const initialKeyEnvelopes = parsed.data.keyEnvelopes ?? [];
  const hasInitialGroupKeys = kind === "group" && initialKeyEnvelopes.length > 0;
  const initialKeyVersion = hasInitialGroupKeys ? (parsed.data.initialKeyVersion ?? 1) : null;

  if (kind === "direct" && memberUserIds.length === 2) {
    const peerUserId = memberUserIds.find((memberUserId) => memberUserId !== user.id);
    if (peerUserId) {
      const existingDirect = await c.env.DB.prepare(
        `SELECT conversations.*
           FROM conversations
           JOIN conversation_members AS self_member
             ON self_member.conversation_id = conversations.id
            AND self_member.user_id = ?
            AND self_member.removed_at IS NULL
           JOIN conversation_members AS peer_member
             ON peer_member.conversation_id = conversations.id
            AND peer_member.user_id = ?
            AND peer_member.removed_at IS NULL
          WHERE conversations.kind = 'direct'
            AND conversations.deleted_at IS NULL
            AND (
              SELECT COUNT(*)
                FROM conversation_members AS count_member
               WHERE count_member.conversation_id = conversations.id
                 AND count_member.removed_at IS NULL
            ) = 2
          ORDER BY conversations.updated_at DESC
          LIMIT 1`
      )
        .bind(user.id, peerUserId)
        .first<{
          id: string;
          title: string | null;
          avatar_url: string | null;
          kind: string;
          current_key_version: number | null;
          created_by_user_id: string;
          created_at: number;
          updated_at: number;
        }>();

      if (existingDirect) {
        return ok(c, { conversation: toConversation(existingDirect) });
      }
    }
  }

  if (
    hasInitialGroupKeys &&
    !(await assertKeyEnvelopeRecipients(c.env.DB, initialKeyEnvelopes, memberUserIds))
  ) {
    return fail(c, 422, "INVALID_KEY_ENVELOPES", "Key envelopes must cover active member devices.");
  }

  const eventId = newConversationEventId();
  await c.env.DB.batch([
    c.env.DB
      .prepare(
        `INSERT INTO conversations (
          id, title, avatar_url, kind, current_key_version,
          created_by_user_id, created_at, updated_at, deleted_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .bind(
        conversationId,
        parsed.data.title ?? null,
        parsed.data.avatarUrl ?? null,
        kind,
        initialKeyVersion,
        user.id,
        now,
        now,
        null
      ),
    ...memberUserIds.map((memberUserId) =>
      c.env.DB
        .prepare(
          `INSERT OR IGNORE INTO conversation_members (
            conversation_id, user_id, role, temp_alias, created_at
          ) VALUES (?, ?, ?, ?, ?)`
        )
        .bind(conversationId, memberUserId, memberUserId === user.id ? "owner" : "member", null, now)
    ),
    ...(hasInitialGroupKeys
      ? keyVersionStatements(c.env.DB, {
          conversationId,
          keyVersion: initialKeyVersion ?? 1,
          actorUserId: user.id,
          senderDeviceId: null,
          reason: "created",
          createdAt: now,
          envelopes: initialKeyEnvelopes
        }).slice(0, -1)
      : []),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId,
      actorUserId: user.id,
      eventType: kind === "group" ? "group_created" : "conversation_created",
      targetUserId: null,
      keyVersion: initialKeyVersion,
      createdAt: now
    })
  ]);

  await broadcastConversationEvent(c.env, {
    type: kind === "group" ? "group_created" : "conversation_created",
    conversationId,
    eventId,
    timestamp: now
  });

  return ok(
    c,
    {
      conversation: {
        id: conversationId,
        title: parsed.data.title ?? null,
        avatarUrl: parsed.data.avatarUrl ?? null,
        kind,
        currentKeyVersion: initialKeyVersion,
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

  const conversation = await selectActiveConversationForUser(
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

conversationsRoutes.patch("/:conversationId", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const parsed = updateConversationRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid update conversation request.");
  }
  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  if (!conversation || !actor || !canManageMembers(actor.role)) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }
  if (conversation.kind !== "group") {
    return fail(
      c,
      409,
      "UNSUPPORTED_CONVERSATION_KIND",
      "Only normal group conversations support synced title changes."
    );
  }

  const now = nowUnixMs();
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    c.env.DB
      .prepare(
        `UPDATE conversations
        SET title = ?, updated_at = ?
        WHERE id = ? AND deleted_at IS NULL`
      )
      .bind(parsed.data.title, now, params.data.conversationId),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: "title_updated",
      targetUserId: null,
      keyVersion: conversation.current_key_version,
      createdAt: now
    })
  ]);
  await broadcastConversationEvent(c.env, {
    type: "title_updated",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, {
    conversation: toConversation({
      ...conversation,
      title: parsed.data.title,
      updated_at: now
    })
  });
});

conversationsRoutes.get("/:conversationId/members", async (c) => {
  const parsed = conversationIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    parsed.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const members = await listConversationMembersIncludingRetained(c.env.DB, parsed.data.conversationId);
  return ok(c, {
    members: members.results.map((member) => ({
      userId: member.user_id,
      displayName: member.display_name ?? "",
      role: member.role,
      tempAlias: member.temp_alias,
      joinedAt: member.created_at,
      removedAt: member.removed_at,
      retainHistory: member.retain_history === 1
    }))
  });
});

conversationsRoutes.post("/:conversationId/members", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const parsed = addConversationMemberRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid member invite request.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  if (!conversation || !actor || !canManageMembers(actor.role)) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }
  if (conversation.kind !== "group") {
    return fail(
      c,
      409,
      "UNSUPPORTED_CONVERSATION_KIND",
      "Only normal group conversations support member invites."
    );
  }

  const now = nowUnixMs();
  if (parsed.data.keyVersion <= (conversation.current_key_version ?? 0)) {
    return fail(c, 409, "STALE_KEY_VERSION", "Key version must be newer than the current version.");
  }
  const currentMembers = await listConversationMembers(c.env.DB, params.data.conversationId);
  const expectedUserIds = Array.from(
    new Set([...currentMembers.results.map((member) => member.user_id), parsed.data.memberUserId])
  );
  if (!(await assertKeyEnvelopeRecipients(c.env.DB, parsed.data.keyEnvelopes, expectedUserIds))) {
    return fail(c, 422, "INVALID_KEY_ENVELOPES", "Key envelopes must cover active member devices.");
  }
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    c.env.DB
      .prepare(
        `INSERT OR IGNORE INTO conversation_members (
          conversation_id, user_id, role, temp_alias, created_at
        ) VALUES (?, ?, ?, ?, ?)`
      )
      .bind(params.data.conversationId, parsed.data.memberUserId, "member", null, now),
    ...keyVersionStatements(c.env.DB, {
    conversationId: params.data.conversationId,
    keyVersion: parsed.data.keyVersion,
    actorUserId: user.id,
    senderDeviceId: null,
    reason: "member_added",
    createdAt: now,
    envelopes: parsed.data.keyEnvelopes
  }),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: "member_added",
      targetUserId: parsed.data.memberUserId,
      keyVersion: parsed.data.keyVersion,
      createdAt: now
    })
  ]);
  await broadcastConversationEvent(c.env, {
    type: "member_added",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, { keyVersion: parsed.data.keyVersion }, 201);
});

conversationsRoutes.delete("/:conversationId/members/:memberUserId", async (c) => {
  const params = conversationMemberParamSchema.safeParse(c.req.param());
  const parsed = removeConversationMemberRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid member removal request.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  const target = await selectConversationMember(
    c.env.DB,
    params.data.conversationId,
    params.data.memberUserId
  );
  const isSelfRemoval = params.data.memberUserId === user.id;
  if (!conversation || !actor || !target || (!isSelfRemoval && !canManageMembers(actor.role))) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }
  if (conversation.kind !== "group") {
    return fail(
      c,
      409,
      "UNSUPPORTED_CONVERSATION_KIND",
      "Only normal group conversations support member removal."
    );
  }
  if (target.role === "owner" && isSelfRemoval) {
    return fail(c, 409, "OWNER_TRANSFER_REQUIRED", "Transfer ownership before the owner leaves.");
  }

  const now = nowUnixMs();
  const keepHistory = parsed.data.keepHistory === true && isSelfRemoval;
  const allowRetain = conversation.allow_retain_history_on_leave !== 0;
  if (parsed.data.keyVersion <= (conversation.current_key_version ?? 0)) {
    return fail(c, 409, "STALE_KEY_VERSION", "Key version must be newer than the current version.");
  }
  const currentMembers = await listConversationMembers(c.env.DB, params.data.conversationId);
  const expectedUserIds = currentMembers.results
    .map((member) => member.user_id)
    .filter((memberUserId) => memberUserId !== params.data.memberUserId);
  if (
    parsed.data.keyEnvelopes.some(
      (envelope) => envelope.recipientUserId === params.data.memberUserId
    ) ||
    !(await assertKeyEnvelopeRecipients(c.env.DB, parsed.data.keyEnvelopes, expectedUserIds))
  ) {
    return fail(c, 422, "INVALID_KEY_ENVELOPES", "Key envelopes must cover remaining active member devices.");
  }
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    c.env.DB
      .prepare(
        keepHistory && allowRetain
          ? `UPDATE conversation_members
            SET removed_at = ?, retain_history = ?
            WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
          : `UPDATE conversation_members
            SET removed_at = ?
            WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
      )
      .bind(
        now,
        ...(keepHistory && allowRetain ? [1] : []),
        params.data.conversationId,
        params.data.memberUserId
      ),
    ...keyVersionStatements(c.env.DB, {
      conversationId: params.data.conversationId,
      keyVersion: parsed.data.keyVersion,
      actorUserId: user.id,
      senderDeviceId: null,
      reason: isSelfRemoval ? "member_left" : "member_removed",
      createdAt: now,
      envelopes: parsed.data.keyEnvelopes
    }),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: isSelfRemoval ? "member_left" : "member_removed",
      targetUserId: params.data.memberUserId,
      keyVersion: parsed.data.keyVersion,
      createdAt: now
    })
  ]);
  await broadcastConversationEvent(c.env, {
    type: isSelfRemoval ? "member_left" : "member_removed",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, { keyVersion: parsed.data.keyVersion, keepHistory: keepHistory && allowRetain });
});

conversationsRoutes.post("/:conversationId/owner", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const parsed = transferConversationOwnerRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid ownership transfer request.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  const target = await selectConversationMember(
    c.env.DB,
    params.data.conversationId,
    parsed.data.newOwnerUserId
  );
  if (!conversation || actor?.role !== "owner" || !target) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }
  const transferKeyVersion = parsed.data.keyVersion;
  const transferKeyEnvelopes = parsed.data.keyEnvelopes;
  if (conversation.kind === "group" && (!transferKeyVersion || !transferKeyEnvelopes?.length)) {
    return fail(
      c,
      422,
      "KEY_ROTATION_REQUIRED",
      "Group ownership transfer requires a new key version."
    );
  }

  const now = nowUnixMs();
  if (conversation.kind === "group" && (transferKeyVersion ?? 0) <= (conversation.current_key_version ?? 0)) {
    return fail(
      c,
      409,
      "STALE_KEY_VERSION",
      "Key version must be newer than the current version."
    );
  }
  if (conversation.kind === "group") {
    const currentMembers = await listConversationMembers(c.env.DB, params.data.conversationId);
    if (
      !(await assertKeyEnvelopeRecipients(
        c.env.DB,
        transferKeyEnvelopes ?? [],
        currentMembers.results.map((member) => member.user_id)
      ))
    ) {
      return fail(c, 422, "INVALID_KEY_ENVELOPES", "Key envelopes must cover active member devices.");
    }
  }
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    ...(conversation.kind === "group"
      ? keyVersionStatements(c.env.DB, {
          conversationId: params.data.conversationId,
          keyVersion: transferKeyVersion ?? 0,
          actorUserId: user.id,
          senderDeviceId: null,
          reason: "owner_transferred",
          createdAt: now,
          envelopes: transferKeyEnvelopes ?? []
        })
      : []),
    c.env.DB
      .prepare(
        `UPDATE conversation_members
        SET role = ?
        WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
      )
      .bind("admin", params.data.conversationId, user.id),
    c.env.DB
      .prepare(
        `UPDATE conversation_members
        SET role = ?
        WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
      )
      .bind("owner", params.data.conversationId, parsed.data.newOwnerUserId),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: "owner_transferred",
      targetUserId: parsed.data.newOwnerUserId,
      keyVersion: parsed.data.keyVersion ?? null,
      createdAt: now
    })
  ]);
  await broadcastConversationEvent(c.env, {
    type: "owner_transferred",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, { ownerUserId: parsed.data.newOwnerUserId });
});

conversationsRoutes.delete("/:conversationId", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  if (!params.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const user = c.get("user");
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const canDelete = conversation?.kind === "direct" || actor?.role === "owner";
  if (!canDelete) {
    return fail(
      c,
      403,
      "CONVERSATION_ACCESS_DENIED",
      "Only direct chat members or the group owner can delete a conversation."
    );
  }

  const now = nowUnixMs();
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: "conversation_dissolved",
      targetUserId: null,
      keyVersion: null,
      createdAt: now
    }),
    c.env.DB
      .prepare(
        `UPDATE conversations
        SET deleted_at = ?, updated_at = ?
        WHERE id = ? AND deleted_at IS NULL`
      )
      .bind(now, now, params.data.conversationId)
  ]);
  await broadcastConversationEvent(c.env, {
    type: "conversation_dissolved",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, { deletedAt: now });
});

conversationsRoutes.post("/:conversationId/key-versions", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const parsed = createConversationKeyVersionRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid key version request.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }
  if (conversation.kind !== "group") {
    return fail(
      c,
      409,
      "UNSUPPORTED_CONVERSATION_KIND",
      "Only normal group conversations support distributed group keys."
    );
  }

  const device = await selectDeviceForUser(c.env.DB, parsed.data.senderDeviceId, user.id);
  if (!device) {
    return fail(c, 404, "DEVICE_NOT_FOUND", "Sender device was not found.");
  }

  const now = nowUnixMs();
  if (parsed.data.keyVersion <= (conversation.current_key_version ?? 0)) {
    return fail(c, 409, "STALE_KEY_VERSION", "Key version must be newer than the current version.");
  }
  const currentMembers = await listConversationMembers(c.env.DB, params.data.conversationId);
  if (
    !(await assertKeyEnvelopeRecipients(
      c.env.DB,
      parsed.data.keyEnvelopes,
      currentMembers.results.map((member) => member.user_id)
    ))
  ) {
    return fail(c, 422, "INVALID_KEY_ENVELOPES", "Key envelopes must cover active member devices.");
  }
  const eventId = newConversationEventId();
  await c.env.DB.batch([
    ...keyVersionStatements(c.env.DB, {
      conversationId: params.data.conversationId,
      keyVersion: parsed.data.keyVersion,
      actorUserId: user.id,
      senderDeviceId: parsed.data.senderDeviceId,
      reason: parsed.data.reason,
      createdAt: now,
      envelopes: parsed.data.keyEnvelopes
    }),
    eventStatement(c.env.DB, {
      id: eventId,
      conversationId: params.data.conversationId,
      actorUserId: user.id,
      eventType: "key_rotated",
      targetUserId: null,
      keyVersion: parsed.data.keyVersion,
      createdAt: now
    })
  ]);
  await broadcastConversationEvent(c.env, {
    type: "key_rotated",
    conversationId: params.data.conversationId,
    eventId,
    timestamp: now
  });

  return ok(c, { keyVersion: parsed.data.keyVersion }, 201);
});

conversationsRoutes.get("/:conversationId/key-envelopes", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const query = listConversationKeyEnvelopesQuerySchema.safeParse(c.req.query());
  if (!params.success || !query.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid key envelope request.");
  }

  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  if (!conversation) {
    return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Conversation access is denied.");
  }

  const result = await listConversationKeyEnvelopesForUser(
    c.env.DB,
    params.data.conversationId,
    user.id,
    query.data.recipientDeviceId ?? null,
    query.data.sinceVersion ?? 0
  );
  return ok(c, { keyEnvelopes: result.results.map(toKeyEnvelope) });
});

conversationsRoutes.get("/:conversationId/events", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  if (!params.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectConversationForUser(
    c.env.DB,
    params.data.conversationId,
    c.get("user").id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }

  const result = await listConversationEventsForUser(
    c.env.DB,
    params.data.conversationId,
    c.get("user").id,
    DEFAULT_PAGE_SIZE
  );
  return ok(c, { events: result.results.map(toEvent) });
});

conversationsRoutes.get("/:conversationId/member-keys", async (c) => {
  const parsed = conversationIdParamSchema.safeParse(c.req.param());
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }

  const conversation = await selectActiveConversationForUser(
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
        keySignature: string | null;
        createdAt: number;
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
      keySignature: row.key_signature ?? null,
      createdAt: row.created_at,
      isActive: row.is_active === 1
    });
    members.set(row.user_id, member);
  }

  return ok(c, {
    members: Array.from(members.values())
  });
});

conversationsRoutes.get("/:conversationId/settings", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  if (!params.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }
  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }
  let pendingDisable: Awaited<ReturnType<typeof selectScreenshotDisableApproval>> = null;
  try {
    pendingDisable = await selectScreenshotDisableApproval(c.env.DB, params.data.conversationId);
  } catch (error) {
    if (!isMissingScreenshotApprovalTableError(error)) {
      throw error;
    }
  }
  return ok(c, {
    allowRetainHistoryOnLeave: conversation.allow_retain_history_on_leave !== 0,
    screenshotProtectionEnabled: conversation.screenshot_protection_enabled !== 0,
    screenshotDisablePending: pendingDisable != null,
    screenshotDisableRequestedByUserId: pendingDisable?.requested_by_user_id ?? null
  });
});

conversationsRoutes.post("/:conversationId/screenshot-notification", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  if (!params.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid conversation id.");
  }
  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  if (!conversation) {
    return fail(c, 404, "CONVERSATION_NOT_FOUND", "Conversation was not found.");
  }
  if (conversation.screenshot_protection_enabled === 0) {
    return ok(c, { notified: false });
  }
  await addEvent(c.env, c.env.DB, {
    conversationId: params.data.conversationId,
    actorUserId: user.id,
    eventType: "screenshot_or_recording_detected",
    targetUserId: null,
    keyVersion: null,
    createdAt: nowUnixMs()
  });
  return ok(c, { notified: true });
});

conversationsRoutes.patch("/:conversationId/settings", async (c) => {
  const params = conversationIdParamSchema.safeParse(c.req.param());
  const parsed = updateConversationSettingRequestSchema.safeParse(await readJson(c));
  if (!params.success || !parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid settings request.");
  }
  const user = c.get("user");
  const conversation = await selectActiveConversationForUser(
    c.env.DB,
    params.data.conversationId,
    user.id
  );
  const actor = await selectConversationMember(c.env.DB, params.data.conversationId, user.id);
  if (!conversation || !actor || actor.role !== "owner") {
    const canEditDirect =
      conversation?.kind === "direct" &&
      actor != null &&
      (actor.role === "owner" || actor.role === "member");
    if (!canEditDirect) {
      return fail(c, 403, "CONVERSATION_ACCESS_DENIED", "Only the group owner can modify settings.");
    }
  }
  if (parsed.data.allowRetainHistoryOnLeave !== undefined) {
    await updateConversationAllowRetainHistory(
      c.env.DB,
      params.data.conversationId,
      parsed.data.allowRetainHistoryOnLeave ? 1 : 0
    );
  }
  if (parsed.data.screenshotProtectionEnabled !== undefined) {
    if (conversation.kind === "direct" && parsed.data.screenshotProtectionEnabled === false) {
      const currentEnabled = conversation.screenshot_protection_enabled !== 0;
      if (currentEnabled) {
        let pending: Awaited<ReturnType<typeof selectScreenshotDisableApproval>> = null;
        try {
          pending = await selectScreenshotDisableApproval(c.env.DB, params.data.conversationId);
        } catch (error) {
          if (isMissingScreenshotApprovalTableError(error)) {
            return fail(
              c,
              500,
              "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
              "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
            );
          }
          throw error;
        }
        const approvedByPeer =
          parsed.data.approveDisableScreenshotProtection === true &&
          pending != null &&
          pending.requested_by_user_id !== user.id;
        if (pending != null && !approvedByPeer) {
          return fail(
            c,
            409,
            pending.requested_by_user_id === user.id
              ? "SCREENSHOT_DISABLE_APPROVAL_PENDING"
              : "SCREENSHOT_DISABLE_APPROVAL_REQUIRES_DECISION",
            pending.requested_by_user_id === user.id
              ? "Disable request is already waiting for the other participant."
              : "The other participant has already requested this change. Approve or reject that request."
          );
        }
        if (!approvedByPeer) {
          try {
            await upsertScreenshotDisableApproval(
              c.env.DB,
              params.data.conversationId,
              user.id,
              nowUnixMs()
            );
          } catch (error) {
            if (isMissingScreenshotApprovalTableError(error)) {
              return fail(
                c,
                500,
                "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
                "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
              );
            }
            throw error;
          }
          await addEvent(c.env, c.env.DB, {
            conversationId: params.data.conversationId,
            actorUserId: user.id,
            eventType: "screenshot_protection_disable_requested",
            targetUserId: null,
            keyVersion: null,
            createdAt: nowUnixMs()
          });
          return fail(
            c,
            409,
            "SCREENSHOT_DISABLE_APPROVAL_REQUIRED",
            "Disable request sent. The other participant must approve to turn this off."
          );
        }
        try {
          await deleteScreenshotDisableApproval(c.env.DB, params.data.conversationId);
        } catch (error) {
          if (isMissingScreenshotApprovalTableError(error)) {
            return fail(
              c,
              500,
              "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
              "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
            );
          }
          throw error;
        }
        await addEvent(c.env, c.env.DB, {
          conversationId: params.data.conversationId,
          actorUserId: user.id,
          eventType: "screenshot_protection_disable_approved",
          targetUserId: pending?.requested_by_user_id ?? null,
          keyVersion: null,
          createdAt: nowUnixMs()
        });
      }
    }
    await updateConversationScreenshotProtection(
      c.env.DB,
      params.data.conversationId,
      parsed.data.screenshotProtectionEnabled ? 1 : 0
    );
    if (parsed.data.screenshotProtectionEnabled) {
      try {
        await deleteScreenshotDisableApproval(c.env.DB, params.data.conversationId);
      } catch (error) {
        if (isMissingScreenshotApprovalTableError(error)) {
          return fail(
            c,
            500,
            "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
            "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
          );
        }
        throw error;
      }
    }
  }
  if (conversation.kind === "direct" && parsed.data.rejectDisableScreenshotProtection === true) {
    let pending: Awaited<ReturnType<typeof selectScreenshotDisableApproval>> = null;
    try {
      pending = await selectScreenshotDisableApproval(c.env.DB, params.data.conversationId);
    } catch (error) {
      if (isMissingScreenshotApprovalTableError(error)) {
        return fail(
          c,
          500,
          "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
          "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
        );
      }
      throw error;
    }
    if (pending && pending.requested_by_user_id !== user.id) {
      try {
        await deleteScreenshotDisableApproval(c.env.DB, params.data.conversationId);
      } catch (error) {
        if (isMissingScreenshotApprovalTableError(error)) {
          return fail(
            c,
            500,
            "SCREENSHOT_DISABLE_APPROVAL_UNAVAILABLE",
            "Screenshot disable approval is temporarily unavailable. Please upgrade database migrations."
          );
        }
        throw error;
      }
      await addEvent(c.env, c.env.DB, {
        conversationId: params.data.conversationId,
        actorUserId: user.id,
        eventType: "screenshot_protection_disable_rejected",
        targetUserId: pending.requested_by_user_id,
        keyVersion: null,
        createdAt: nowUnixMs()
      });
    }
  }
  return ok(c, {
    allowRetainHistoryOnLeave:
      parsed.data.allowRetainHistoryOnLeave ?? (conversation.allow_retain_history_on_leave !== 0),
    screenshotProtectionEnabled:
      parsed.data.screenshotProtectionEnabled ?? (conversation.screenshot_protection_enabled !== 0)
  });
});

conversationsRoutes.post("/temporary-rooms", async (c) => {
  const parsed = createTemporaryRoomRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid temporary room request.");
  }

  const user = c.get("user");
  const now = nowUnixMs();
  const conversationId = newConversationId();
  const roomCode = createRoomCode();
  const maxMembers = parsed.data.maxMembers ?? 20;
  const closesAt = now + TEMPORARY_ROOM_TTL_MS;

  await insertConversation(c.env.DB, {
    id: conversationId,
    title: parsed.data.title ?? null,
    avatar_url: null,
    kind: "temporary",
    current_key_version: 0,
    created_by_user_id: user.id,
    created_at: now,
    updated_at: now,
    deleted_at: null
  });
  await insertConversationMember(c.env.DB, {
    conversationId,
    userId: user.id,
    role: "owner",
    tempAlias: 1,
    createdAt: now
  });
  await insertTemporaryRoom(c.env.DB, {
    conversation_id: conversationId,
    room_code_hash: await roomCodeHash(c.env.SESSION_TOKEN_SECRET, roomCode),
    closes_at: closesAt,
    max_members: maxMembers,
    created_at: now,
    closed_at: null
  });
  await addEvent(c.env, c.env.DB, {
    conversationId,
    actorUserId: user.id,
    eventType: "temporary_room_created",
    targetUserId: user.id,
    keyVersion: 0,
    createdAt: now
  });

  return ok(
    c,
    {
      roomCode,
      closesAt,
      conversation: {
        id: conversationId,
        title: parsed.data.title ?? null,
        kind: "temporary",
        currentKeyVersion: 0,
        tempAlias: 1,
        createdAt: now,
        updatedAt: now
      }
    },
    201
  );
});

conversationsRoutes.post("/temporary-rooms/join", async (c) => {
  const parsed = joinTemporaryRoomRequestSchema.safeParse(await readJson(c));
  if (!parsed.success) {
    return fail(c, 422, "VALIDATION_ERROR", "Invalid temporary room join request.");
  }

  const user = c.get("user");
  const now = nowUnixMs();
  const room = await selectOpenTemporaryRoomByCodeHash(
    c.env.DB,
    await roomCodeHash(c.env.SESSION_TOKEN_SECRET, parsed.data.roomCode),
    now
  );
  if (!room) {
    return fail(c, 404, "TEMPORARY_ROOM_NOT_FOUND", "Temporary room was not found or has expired.");
  }

  const existing = await selectConversationMember(c.env.DB, room.conversation_id, user.id);
  if (existing) {
    const conversation = await selectConversationForUser(c.env.DB, room.conversation_id, user.id);
    return ok(c, {
      conversation: conversation ? toConversation(conversation) : null,
      tempAlias: existing.temp_alias,
      closesAt: room.closes_at
    });
  }

  const activeCount = await countActiveConversationMembers(c.env.DB, room.conversation_id);
  const count = activeCount?.count ?? 0;
  if (count >= room.max_members) {
    return fail(c, 409, "TEMPORARY_ROOM_FULL", "Temporary room is full.");
  }

  const tempAlias = count + 1;
  await insertConversationMember(c.env.DB, {
    conversationId: room.conversation_id,
    userId: user.id,
    role: "member",
    tempAlias,
    createdAt: now
  });
  await addEvent(c.env, c.env.DB, {
    conversationId: room.conversation_id,
    actorUserId: user.id,
    eventType: "temporary_member_joined",
    targetUserId: user.id,
    keyVersion: 0,
    createdAt: now
  });

  const conversation = await selectConversationForUser(c.env.DB, room.conversation_id, user.id);
  return ok(c, {
    conversation: conversation ? toConversation(conversation) : null,
    tempAlias,
    closesAt: room.closes_at
  });
});
