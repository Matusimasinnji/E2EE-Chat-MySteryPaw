export type UserRow = {
  id: string;
  email: string;
  display_name: string;
  password_hash: string;
  password_salt: string;
  password_algorithm: string;
  password_params_json: string;
  contact_code: string | null;
  is_guest: number;
  created_at: number;
  updated_at: number;
  disabled_at: number | null;
};

export type UserPublicRow = {
  id: string;
  email: string;
  display_name: string;
  contact_code: string | null;
  is_guest: number;
};

export type ActiveSessionRow = {
  session_id: string;
  user_id: string;
  email: string;
  display_name: string;
  contact_code: string | null;
  is_guest: number;
  disabled_at: number | null;
};

export type DeviceRow = {
  id: string;
  user_id: string;
  device_name: string;
  platform: string | null;
  public_identity_key: string | null;
  created_at: number;
  revoked_at: number | null;
};

export type DeviceKeyRow = {
  id: string;
  device_id: string;
  user_id: string;
  identity_public_key: string;
  identity_algorithm: string;
  encryption_public_key: string;
  encryption_algorithm: string;
  public_fingerprint: string;
  key_signature?: string | null;
  is_active: number;
  created_at: number;
  revoked_at: number | null;
};

export const DEVICE_KEYS_REQUIRED_COLUMNS = [
  "id",
  "device_id",
  "user_id",
  "identity_public_key",
  "identity_algorithm",
  "encryption_public_key",
  "encryption_algorithm",
  "public_fingerprint",
  "is_active",
  "created_at",
  "revoked_at"
] as const;

export type ConversationMemberKeyRow = {
  user_id: string;
  email?: string;
  display_name: string;
  contact_code?: string | null;
  is_guest?: number;
  key_id: string;
  device_id: string;
  identity_public_key: string;
  identity_algorithm: string;
  encryption_public_key: string;
  encryption_algorithm: string;
  public_fingerprint: string;
  key_signature?: string | null;
  is_active: number;
  created_at: number;
};

export type ConversationRow = {
  id: string;
  title: string | null;
  avatar_url: string | null;
  kind: string;
  current_key_version: number | null;
  created_by_user_id: string;
  allow_retain_history_on_leave?: number;
  screenshot_protection_enabled?: number;
  first_message_at?: number | null;
  last_message_at?: number | null;
  message_count?: number;
  created_at: number;
  updated_at: number;
  deleted_at: number | null;
};

export type ConversationMemberRow = {
  conversation_id: string;
  user_id: string;
  role: string;
  temp_alias: number | null;
  retain_history?: number;
  created_at: number;
  removed_at: number | null;
  display_name?: string;
  email?: string;
  contact_code?: string | null;
  is_guest?: number;
};

export type ConversationKeyEnvelopeRow = {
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
};

export type ConversationEventRow = {
  id: string;
  conversation_id: string;
  actor_user_id: string | null;
  event_type: string;
  target_user_id: string | null;
  key_version: number | null;
  created_at: number;
};

export type TemporaryRoomRow = {
  conversation_id: string;
  room_code_hash: string;
  closes_at: number;
  max_members: number;
  created_at: number;
  closed_at: number | null;
};

export type MessageRow = {
  id: string;
  conversation_id: string;
  client_message_id: string | null;
  sender_user_id: string;
  sender_device_id: string;
  ciphertext: string;
  nonce: string;
  header_json: string;
  key_version: number | null;
  created_at: number;
  deleted_at: number | null;
};

export type AttachmentRow = {
  id: string;
  conversation_id: string;
  uploader_user_id: string;
  r2_object_key: string;
  ciphertext_sha256: string | null;
  byte_size: number;
  mime_hint: string | null;
  created_at: number;
  completed_at: number | null;
};

export const selectUserByEmail = (db: D1Database, email: string) =>
  db.prepare("SELECT * FROM users WHERE email = ? LIMIT 1").bind(email).first<UserRow>();

export const selectUserByContactCode = (db: D1Database, contactCode: string) =>
  db
    .prepare("SELECT * FROM users WHERE contact_code = ? AND disabled_at IS NULL LIMIT 1")
    .bind(contactCode)
    .first<UserRow>();

export const selectUserById = (db: D1Database, userId: string) =>
  db.prepare("SELECT * FROM users WHERE id = ? LIMIT 1").bind(userId).first<UserRow>();

export const updateUserDisplayName = (
  db: D1Database,
  userId: string,
  displayName: string,
  updatedAt: number
) =>
  db
    .prepare(
      "UPDATE users SET display_name = ?, updated_at = ? WHERE id = ? AND disabled_at IS NULL"
    )
    .bind(displayName, updatedAt, userId)
    .run();

export const updateUserEmail = (db: D1Database, userId: string, email: string, updatedAt: number) =>
  db
    .prepare("UPDATE users SET email = ?, updated_at = ? WHERE id = ? AND disabled_at IS NULL")
    .bind(email, updatedAt, userId)
    .run();

export const updateUserPassword = (
  db: D1Database,
  userId: string,
  password: {
    passwordHash: string;
    passwordSalt: string;
    passwordAlgorithm: string;
    passwordParamsJson: string;
  },
  updatedAt: number
) =>
  db
    .prepare(
      `UPDATE users
      SET password_hash = ?,
        password_salt = ?,
        password_algorithm = ?,
        password_params_json = ?,
        updated_at = ?
      WHERE id = ? AND disabled_at IS NULL`
    )
    .bind(
      password.passwordHash,
      password.passwordSalt,
      password.passwordAlgorithm,
      password.passwordParamsJson,
      updatedAt,
      userId
    )
    .run();

export const searchUsersByEmail = (
  db: D1Database,
  emailQuery: string,
  requesterUserId: string,
  limit: number
) =>
  db
    .prepare(
      `SELECT id, email, display_name, contact_code, is_guest
      FROM users
      WHERE email LIKE ?
        AND id != ?
        AND disabled_at IS NULL
      ORDER BY email ASC
      LIMIT ?`
    )
    .bind(`%${emailQuery}%`, requesterUserId, limit)
    .all<UserPublicRow>();

export const insertUser = (
  db: D1Database,
  user: {
    id: string;
    email: string;
    displayName: string;
    passwordHash: string;
    passwordSalt: string;
    passwordAlgorithm: string;
    passwordParamsJson: string;
    contactCode?: string | null;
    isGuest?: boolean;
    createdAt: number;
    updatedAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO users (
        id, email, display_name, password_hash, password_salt,
        password_algorithm, password_params_json, contact_code, is_guest,
        created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      user.id,
      user.email,
      user.displayName,
      user.passwordHash,
      user.passwordSalt,
      user.passwordAlgorithm,
      user.passwordParamsJson,
      user.contactCode ?? null,
      user.isGuest === true ? 1 : 0,
      user.createdAt,
      user.updatedAt
    )
    .run();

export const insertSession = (
  db: D1Database,
  session: {
    id: string;
    userId: string;
    tokenHash: string;
    userAgentHash: string | null;
    ipHash: string | null;
    createdAt: number;
    expiresAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO sessions (
        id, user_id, token_hash, user_agent_hash, ip_hash, created_at, expires_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      session.id,
      session.userId,
      session.tokenHash,
      session.userAgentHash,
      session.ipHash,
      session.createdAt,
      session.expiresAt
    )
    .run();

export const selectActiveSessionByTokenHash = (db: D1Database, tokenHash: string, now: number) =>
  db
    .prepare(
      `SELECT
        sessions.id AS session_id,
        sessions.user_id AS user_id,
        users.email AS email,
        users.display_name AS display_name,
        users.contact_code AS contact_code,
        users.is_guest AS is_guest,
        users.disabled_at AS disabled_at
      FROM sessions
      INNER JOIN users ON users.id = sessions.user_id
      WHERE sessions.token_hash = ?
        AND sessions.expires_at > ?
        AND sessions.revoked_at IS NULL
      LIMIT 1`
    )
    .bind(tokenHash, now)
    .first<ActiveSessionRow>();

export const revokeSession = (db: D1Database, sessionId: string, revokedAt: number) =>
  db
    .prepare("UPDATE sessions SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL")
    .bind(revokedAt, sessionId)
    .run();

export const insertDevice = (
  db: D1Database,
  device: {
    id: string;
    userId: string;
    deviceName: string;
    platform: string | null;
    publicIdentityKey: string | null;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO devices (
        id, user_id, device_name, platform, public_identity_key, created_at
      ) VALUES (?, ?, ?, ?, ?, ?)`
    )
    .bind(
      device.id,
      device.userId,
      device.deviceName,
      device.platform,
      device.publicIdentityKey,
      device.createdAt
    )
    .run();

export const insertIdentityKey = (
  db: D1Database,
  identityKey: {
    id: string;
    userId: string;
    deviceId: string;
    publicKey: string;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO identity_keys (id, user_id, device_id, public_key, created_at)
      VALUES (?, ?, ?, ?, ?)`
    )
    .bind(
      identityKey.id,
      identityKey.userId,
      identityKey.deviceId,
      identityKey.publicKey,
      identityKey.createdAt
    )
    .run();

export const listDevicesByUserId = (db: D1Database, userId: string) =>
  db
    .prepare(
      `SELECT * FROM devices
      WHERE user_id = ? AND revoked_at IS NULL
      ORDER BY created_at DESC`
    )
    .bind(userId)
    .all<DeviceRow>();

export const selectDeviceForUser = (db: D1Database, deviceId: string, userId: string) =>
  db
    .prepare(
      `SELECT * FROM devices
      WHERE id = ? AND user_id = ? AND revoked_at IS NULL
      LIMIT 1`
    )
    .bind(deviceId, userId)
    .first<DeviceRow>();

export const selectDeviceKeyForUser = (db: D1Database, keyId: string, userId: string) =>
  db
    .prepare(
      `SELECT * FROM device_keys
      WHERE id = ? AND user_id = ?
      LIMIT 1`
    )
    .bind(keyId, userId)
    .first<DeviceKeyRow>();

export const insertPrekey = (
  db: D1Database,
  prekey: { id: string; userId: string; deviceId: string; publicKey: string; createdAt: number }
) =>
  db
    .prepare(
      `INSERT INTO prekeys (id, user_id, device_id, public_key, created_at)
      VALUES (?, ?, ?, ?, ?)`
    )
    .bind(prekey.id, prekey.userId, prekey.deviceId, prekey.publicKey, prekey.createdAt)
    .run();

export const selectConsumablePrekey = (db: D1Database, userId: string, deviceId: string) =>
  db
    .prepare(
      `SELECT id, user_id, device_id, public_key, used_at, created_at
      FROM prekeys
      WHERE user_id = ? AND device_id = ? AND used_at IS NULL
      ORDER BY created_at ASC
      LIMIT 1`
    )
    .bind(userId, deviceId)
    .first<{
      id: string;
      user_id: string;
      device_id: string;
      public_key: string;
      used_at: number | null;
      created_at: number;
    }>();

export const markPrekeyUsed = (db: D1Database, prekeyId: string, usedAt: number) =>
  db
    .prepare("UPDATE prekeys SET used_at = ? WHERE id = ? AND used_at IS NULL")
    .bind(usedAt, prekeyId)
    .run();

export const selectPrekeysForUser = (db: D1Database, userId: string) =>
  db
    .prepare(
      `SELECT id, user_id, device_id, public_key, used_at, created_at
      FROM prekeys
      WHERE user_id = ? AND used_at IS NULL
      ORDER BY created_at ASC
      LIMIT 100`
    )
    .bind(userId)
    .all<{
      id: string;
      user_id: string;
      device_id: string;
      public_key: string;
      used_at: number | null;
      created_at: number;
    }>();

export const deactivateActiveDeviceKeys = (db: D1Database, deviceId: string, revokedAt: number) =>
  db
    .prepare(
      `UPDATE device_keys
      SET is_active = 0, revoked_at = ?
      WHERE device_id = ?
        AND is_active = 1
        AND revoked_at IS NULL`
    )
    .bind(revokedAt, deviceId)
    .run();

export const insertDeviceKeyVersion = (
  db: D1Database,
  keys: {
    id: string;
    deviceId: string;
    userId: string;
    identityPublicKey: string;
    identityAlgorithm: string;
    encryptionPublicKey: string;
    encryptionAlgorithm: string;
    publicFingerprint: string;
    keySignature?: string | null;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `INSERT INTO device_keys (
        id, device_id, user_id, identity_public_key, identity_algorithm,
        encryption_public_key, encryption_algorithm, public_fingerprint,
        key_signature, is_active, created_at, revoked_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, NULL)`
    )
    .bind(
      keys.id,
      keys.deviceId,
      keys.userId,
      keys.identityPublicKey,
      keys.identityAlgorithm,
      keys.encryptionPublicKey,
      keys.encryptionAlgorithm,
      keys.publicFingerprint,
      keys.keySignature,
      keys.createdAt
    )
    .run();

export const activateDeviceKeyVersion = (
  db: D1Database,
  key: {
    id: string;
    deviceId: string;
    userId: string;
    identityPublicKey: string;
    encryptionPublicKey: string;
    publicFingerprint: string;
    keySignature?: string | null;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `UPDATE device_keys
      SET public_fingerprint = ?,
        key_signature = ?,
        created_at = ?,
        is_active = 1,
        revoked_at = NULL
      WHERE id = ?
        AND device_id = ?
        AND user_id = ?
        AND identity_public_key = ?
        AND encryption_public_key = ?`
    )
    .bind(
      key.publicFingerprint,
      key.keySignature ?? null,
      key.createdAt,
      key.id,
      key.deviceId,
      key.userId,
      key.identityPublicKey,
      key.encryptionPublicKey
    )
    .run();

export const listMemberDeviceKeysForConversation = (db: D1Database, conversationId: string) =>
  db
    .prepare(
      `SELECT
        users.id AS user_id,
        users.email AS email,
        users.display_name AS display_name,
        users.contact_code AS contact_code,
        users.is_guest AS is_guest,
        device_keys.id AS key_id,
        devices.id AS device_id,
        device_keys.identity_public_key AS identity_public_key,
        device_keys.identity_algorithm AS identity_algorithm,
        device_keys.encryption_public_key AS encryption_public_key,
        device_keys.encryption_algorithm AS encryption_algorithm,
        device_keys.public_fingerprint AS public_fingerprint,
        device_keys.key_signature AS key_signature,
        device_keys.is_active AS is_active,
        device_keys.created_at AS created_at
      FROM conversation_members
      INNER JOIN users ON users.id = conversation_members.user_id
      INNER JOIN devices ON devices.user_id = users.id AND devices.revoked_at IS NULL
      INNER JOIN device_keys ON device_keys.device_id = devices.id
      WHERE conversation_members.conversation_id = ?
        AND conversation_members.removed_at IS NULL
        AND users.disabled_at IS NULL
        AND device_keys.is_active = 1
        AND device_keys.revoked_at IS NULL
      ORDER BY users.display_name ASC, devices.created_at ASC`
    )
    .bind(conversationId)
    .all<ConversationMemberKeyRow>();

export const listActiveDeviceKeysForUsers = (db: D1Database, userIds: string[]) => {
  if (userIds.length === 0) {
    return Promise.resolve({ results: [] } as unknown as D1Result<ConversationMemberKeyRow>);
  }
  const placeholders = userIds.map(() => "?").join(", ");
  return db
    .prepare(
      `SELECT
        users.id AS user_id,
        users.display_name AS display_name,
        device_keys.id AS key_id,
        devices.id AS device_id,
        device_keys.identity_public_key AS identity_public_key,
        device_keys.identity_algorithm AS identity_algorithm,
        device_keys.encryption_public_key AS encryption_public_key,
        device_keys.encryption_algorithm AS encryption_algorithm,
        device_keys.public_fingerprint AS public_fingerprint,
        device_keys.key_signature AS key_signature,
        device_keys.is_active AS is_active,
        device_keys.created_at AS created_at
      FROM users
      INNER JOIN devices ON devices.user_id = users.id AND devices.revoked_at IS NULL
      INNER JOIN device_keys ON device_keys.device_id = devices.id
      WHERE users.id IN (${placeholders})
        AND users.disabled_at IS NULL
        AND device_keys.is_active = 1
        AND device_keys.revoked_at IS NULL
      ORDER BY users.display_name ASC, devices.created_at ASC`
    )
    .bind(...userIds)
    .all<ConversationMemberKeyRow>();
};

export const insertConversation = (db: D1Database, conversation: ConversationRow) =>
  db
    .prepare(
      `INSERT INTO conversations (
        id, title, avatar_url, kind, current_key_version,
        created_by_user_id, created_at, updated_at, deleted_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      conversation.id,
      conversation.title,
      conversation.avatar_url,
      conversation.kind,
      conversation.current_key_version,
      conversation.created_by_user_id,
      conversation.created_at,
      conversation.updated_at,
      conversation.deleted_at
    )
    .run();

export const insertConversationMember = (
  db: D1Database,
  member: {
    conversationId: string;
    userId: string;
    role: string;
    createdAt: number;
    tempAlias?: number | null;
  }
) =>
  db
    .prepare(
      `INSERT OR IGNORE INTO conversation_members (
        conversation_id, user_id, role, temp_alias, created_at
      ) VALUES (?, ?, ?, ?, ?)`
    )
    .bind(
      member.conversationId,
      member.userId,
      member.role,
      member.tempAlias ?? null,
      member.createdAt
    )
    .run();

export const selectConversationForUser = (db: D1Database, conversationId: string, userId: string) =>
  selectConversationForUserHistory(db, conversationId, userId);

export const selectConversationForUserHistory = (
  db: D1Database,
  conversationId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT conversations.*
      FROM conversations
      INNER JOIN conversation_members ON conversation_members.conversation_id = conversations.id
      WHERE conversations.id = ?
        AND conversation_members.user_id = ?
        AND (conversation_members.removed_at IS NULL OR conversation_members.retain_history = 1)
        AND conversations.created_at >= conversation_members.created_at
        AND conversations.deleted_at IS NULL
      LIMIT 1`
    )
    .bind(conversationId, userId)
    .first<ConversationRow>();

export const selectActiveConversationForUser = (
  db: D1Database,
  conversationId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT conversations.*
      FROM conversations
      INNER JOIN conversation_members ON conversation_members.conversation_id = conversations.id
      WHERE conversations.id = ?
        AND conversation_members.user_id = ?
        AND conversation_members.removed_at IS NULL
        AND conversations.deleted_at IS NULL
      LIMIT 1`
    )
    .bind(conversationId, userId)
    .first<ConversationRow>();

export const selectConversationById = (db: D1Database, conversationId: string) =>
  db
    .prepare("SELECT * FROM conversations WHERE id = ? AND deleted_at IS NULL LIMIT 1")
    .bind(conversationId)
    .first<ConversationRow>();

export const selectConversationMember = (db: D1Database, conversationId: string, userId: string) =>
  db
    .prepare(
      `SELECT * FROM conversation_members
      WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL
      LIMIT 1`
    )
    .bind(conversationId, userId)
    .first<ConversationMemberRow>();

export const listConversationMembers = (db: D1Database, conversationId: string) =>
  db
    .prepare(
      `SELECT
        conversation_members.*,
        users.email AS email,
        users.display_name AS display_name,
        users.contact_code AS contact_code,
        users.is_guest AS is_guest
      FROM conversation_members
      INNER JOIN users ON users.id = conversation_members.user_id
      WHERE conversation_members.conversation_id = ?
        AND conversation_members.removed_at IS NULL
        AND users.disabled_at IS NULL
      ORDER BY conversation_members.created_at ASC`
    )
    .bind(conversationId)
    .all<ConversationMemberRow>();

export const countActiveConversationMembers = (db: D1Database, conversationId: string) =>
  db
    .prepare(
      `SELECT COUNT(*) AS count
      FROM conversation_members
      WHERE conversation_id = ? AND removed_at IS NULL`
    )
    .bind(conversationId)
    .first<{ count: number }>();

export const updateConversationCurrentKeyVersion = (
  db: D1Database,
  conversationId: string,
  keyVersion: number,
  updatedAt: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET current_key_version = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(keyVersion, updatedAt, conversationId)
    .run();

export const updateConversationDeletedAt = (
  db: D1Database,
  conversationId: string,
  deletedAt: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET deleted_at = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(deletedAt, deletedAt, conversationId)
    .run();

export const updateConversationTitle = (
  db: D1Database,
  conversationId: string,
  title: string,
  updatedAt: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET title = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(title, updatedAt, conversationId)
    .run();

export const updateConversationMemberRemovedAt = (
  db: D1Database,
  conversationId: string,
  userId: string,
  removedAt: number
) =>
  db
    .prepare(
      `UPDATE conversation_members
      SET removed_at = ?
      WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
    )
    .bind(removedAt, conversationId, userId)
    .run();

export const updateConversationMemberRole = (
  db: D1Database,
  conversationId: string,
  userId: string,
  role: string
) =>
  db
    .prepare(
      `UPDATE conversation_members
      SET role = ?
      WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
    )
    .bind(role, conversationId, userId)
    .run();

export const insertConversationKeyVersion = (
  db: D1Database,
  item: {
    conversationId: string;
    version: number;
    createdByUserId: string;
    createdByDeviceId: string | null;
    reason: string;
    createdAt: number;
  }
) =>
  db
    .prepare(
      `INSERT OR IGNORE INTO conversation_key_versions (
        conversation_id, version, created_by_user_id, created_by_device_id, reason, created_at
      ) VALUES (?, ?, ?, ?, ?, ?)`
    )
    .bind(
      item.conversationId,
      item.version,
      item.createdByUserId,
      item.createdByDeviceId,
      item.reason,
      item.createdAt
    )
    .run();

export const insertConversationKeyEnvelope = (
  db: D1Database,
  envelope: ConversationKeyEnvelopeRow
) =>
  db
    .prepare(
      `INSERT INTO conversation_key_envelopes (
        id, conversation_id, key_version, recipient_user_id, recipient_device_id,
        recipient_key_id, sender_user_id, sender_device_id, encrypted_group_key,
        algorithm, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      envelope.id,
      envelope.conversation_id,
      envelope.key_version,
      envelope.recipient_user_id,
      envelope.recipient_device_id,
      envelope.recipient_key_id,
      envelope.sender_user_id,
      envelope.sender_device_id,
      envelope.encrypted_group_key,
      envelope.algorithm,
      envelope.created_at
    )
    .run();

export const listConversationKeyEnvelopesForUser = (
  db: D1Database,
  conversationId: string,
  userId: string,
  recipientDeviceId: string | null,
  sinceVersion: number
) =>
  db
    .prepare(
      `SELECT *
      FROM conversation_key_envelopes
      INNER JOIN conversation_members
        ON conversation_members.conversation_id = conversation_key_envelopes.conversation_id
       AND conversation_members.user_id = conversation_key_envelopes.recipient_user_id
      WHERE conversation_key_envelopes.conversation_id = ?
        AND conversation_key_envelopes.recipient_user_id = ?
        AND (? IS NULL OR conversation_key_envelopes.recipient_device_id = ?)
        AND conversation_key_envelopes.key_version > ?
        AND conversation_members.removed_at IS NULL
        AND conversation_key_envelopes.created_at >= conversation_members.created_at
      ORDER BY conversation_key_envelopes.key_version ASC, conversation_key_envelopes.created_at ASC`
    )
    .bind(conversationId, userId, recipientDeviceId, recipientDeviceId, sinceVersion)
    .all<ConversationKeyEnvelopeRow>();

export const insertConversationEvent = (db: D1Database, event: ConversationEventRow) =>
  db
    .prepare(
      `INSERT INTO conversation_events (
        id, conversation_id, actor_user_id, event_type, target_user_id, key_version, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      event.id,
      event.conversation_id,
      event.actor_user_id,
      event.event_type,
      event.target_user_id,
      event.key_version,
      event.created_at
    )
    .run();

export const listConversationEventsForUser = (
  db: D1Database,
  conversationId: string,
  userId: string,
  limit: number
) =>
  db
    .prepare(
      `SELECT conversation_events.*
      FROM conversation_events
      INNER JOIN conversation_members
        ON conversation_members.conversation_id = conversation_events.conversation_id
      WHERE conversation_events.conversation_id = ?
        AND conversation_members.user_id = ?
        AND conversation_events.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND conversation_events.created_at <= conversation_members.removed_at
          )
        )
      ORDER BY conversation_events.created_at DESC, conversation_events.id DESC
      LIMIT ?`
    )
    .bind(conversationId, userId, limit)
    .all<ConversationEventRow>();

export const listSyncEventsForUser = (
  db: D1Database,
  userId: string,
  since: number,
  limit: number
) =>
  db
    .prepare(
      `SELECT conversation_events.*
      FROM conversation_events
      INNER JOIN conversation_members
        ON conversation_members.conversation_id = conversation_events.conversation_id
      INNER JOIN conversations ON conversations.id = conversation_events.conversation_id
      WHERE conversation_members.user_id = ?
        AND conversations.deleted_at IS NULL
        AND conversation_events.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND conversation_events.created_at <= conversation_members.removed_at
          )
        )
        AND conversation_events.created_at > ?
      ORDER BY conversation_events.created_at ASC, conversation_events.id ASC
      LIMIT ?`
    )
    .bind(userId, since, limit)
    .all<ConversationEventRow>();

export const insertTemporaryRoom = (db: D1Database, room: TemporaryRoomRow) =>
  db
    .prepare(
      `INSERT INTO temporary_rooms (
        conversation_id, room_code_hash, closes_at, max_members, created_at, closed_at
      ) VALUES (?, ?, ?, ?, ?, ?)`
    )
    .bind(
      room.conversation_id,
      room.room_code_hash,
      room.closes_at,
      room.max_members,
      room.created_at,
      room.closed_at
    )
    .run();

export const selectOpenTemporaryRoomByCodeHash = (
  db: D1Database,
  roomCodeHash: string,
  now: number
) =>
  db
    .prepare(
      `SELECT *
      FROM temporary_rooms
      WHERE room_code_hash = ?
        AND closes_at > ?
        AND closed_at IS NULL
      LIMIT 1`
    )
    .bind(roomCodeHash, now)
    .first<TemporaryRoomRow>();

export const selectTemporaryRoomByConversation = (db: D1Database, conversationId: string) =>
  db
    .prepare("SELECT * FROM temporary_rooms WHERE conversation_id = ? LIMIT 1")
    .bind(conversationId)
    .first<TemporaryRoomRow>();

export const listConversationsForUser = (db: D1Database, userId: string, limit: number) =>
  db
    .prepare(
      `SELECT conversations.*
      FROM conversations
      INNER JOIN conversation_members ON conversation_members.conversation_id = conversations.id
      WHERE conversation_members.user_id = ?
        AND (conversation_members.removed_at IS NULL OR conversation_members.retain_history = 1)
        AND conversations.created_at >= conversation_members.created_at
        AND conversations.deleted_at IS NULL
        AND (
          conversations.kind != 'direct'
          OR conversations.created_by_user_id = ?
          OR conversations.message_count > 0
        )
      ORDER BY conversations.updated_at DESC
      LIMIT ?`
    )
    .bind(userId, userId, limit)
    .all<ConversationRow>();

export const listSyncConversationsForUser = (
  db: D1Database,
  userId: string,
  since: number,
  limit: number
) =>
  db
    .prepare(
      `SELECT conversations.*
      FROM conversations
      INNER JOIN conversation_members ON conversation_members.conversation_id = conversations.id
      WHERE conversation_members.user_id = ?
        AND (conversation_members.removed_at IS NULL OR conversation_members.retain_history = 1)
        AND conversations.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR conversations.updated_at <= conversation_members.removed_at
          OR conversation_members.removed_at > ?
        )
        AND conversations.deleted_at IS NULL
        AND (
          conversations.kind != 'direct'
          OR conversations.created_by_user_id = ?
          OR conversations.message_count > 0
        )
        AND (
          conversations.updated_at > ?
          OR conversation_members.removed_at > ?
        )
      ORDER BY conversations.updated_at DESC
      LIMIT ?`
    )
    .bind(userId, userId, since, since, limit)
    .all<ConversationRow>();

export const insertMessage = (db: D1Database, message: MessageRow) =>
  db
    .prepare(
      `INSERT INTO messages (
        id, conversation_id, client_message_id, sender_user_id, sender_device_id,
        ciphertext, nonce, header_json, key_version, created_at, deleted_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      message.id,
      message.conversation_id,
      message.client_message_id,
      message.sender_user_id,
      message.sender_device_id,
      message.ciphertext,
      message.nonce,
      message.header_json,
      message.key_version,
      message.created_at,
      message.deleted_at
    )
    .run();

export const selectMessageByClientMessageId = (
  db: D1Database,
  conversationId: string,
  senderUserId: string,
  clientMessageId: string
) =>
  db
    .prepare(
      `SELECT *
      FROM messages
      WHERE conversation_id = ?
        AND sender_user_id = ?
        AND client_message_id = ?
      LIMIT 1`
    )
    .bind(conversationId, senderUserId, clientMessageId)
    .first<MessageRow>();

export const updateConversationTimestamp = (
  db: D1Database,
  conversationId: string,
  updatedAt: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(updatedAt, conversationId)
    .run();

export const selectMessageForConversationMember = (
  db: D1Database,
  messageId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT messages.*
      FROM messages
      INNER JOIN conversation_members ON conversation_members.conversation_id = messages.conversation_id
      INNER JOIN conversations ON conversations.id = messages.conversation_id
      WHERE messages.id = ?
        AND conversation_members.user_id = ?
        AND messages.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND messages.created_at <= conversation_members.removed_at
          )
        )
        AND conversations.deleted_at IS NULL
      LIMIT 1`
    )
    .bind(messageId, userId)
    .first<MessageRow>();

export const recallMessage = (db: D1Database, messageId: string, recalledAt: number) =>
  db
    .prepare(
      `UPDATE messages
      SET ciphertext = 'recalled',
          nonce = 'recalled',
          header_json = '{"kind":"message_recalled"}',
          deleted_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(recalledAt, messageId)
    .run();

export const listMessagesForConversation = (
  db: D1Database,
  conversationId: string,
  userId: string,
  limit: number,
  cursor?: number
) =>
  db
    .prepare(
      `SELECT messages.*
      FROM messages
      INNER JOIN conversation_members ON conversation_members.conversation_id = messages.conversation_id
      WHERE messages.conversation_id = ?
        AND conversation_members.user_id = ?
        AND messages.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND messages.created_at <= conversation_members.removed_at
          )
        )
        ${cursor != null ? "AND messages.created_at < ?" : ""}
      ORDER BY messages.created_at DESC, messages.id DESC
      LIMIT ?`
    )
    .bind(conversationId, userId, ...(cursor != null ? [cursor] : []), limit)
    .all<MessageRow>();

export const listSyncMessagesForUser = (
  db: D1Database,
  userId: string,
  since: number,
  limit: number
) =>
  db
    .prepare(
      `SELECT messages.*
      FROM messages
      INNER JOIN conversation_members ON conversation_members.conversation_id = messages.conversation_id
      INNER JOIN conversations ON conversations.id = messages.conversation_id
      WHERE conversation_members.user_id = ?
        AND conversations.deleted_at IS NULL
        AND messages.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND messages.created_at <= conversation_members.removed_at
          )
        )
        AND messages.created_at > ?
      ORDER BY messages.created_at ASC, messages.id ASC
      LIMIT ?`
    )
    .bind(userId, since, limit)
    .all<MessageRow>();

export const insertAttachment = (
  db: D1Database,
  attachment: AttachmentRow & { created_at: number }
) =>
  db
    .prepare(
      `INSERT INTO attachments (
        id, conversation_id, uploader_user_id, r2_object_key, byte_size, mime_hint, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?)`
    )
    .bind(
      attachment.id,
      attachment.conversation_id,
      attachment.uploader_user_id,
      attachment.r2_object_key,
      attachment.byte_size,
      attachment.mime_hint,
      attachment.created_at
    )
    .run();

export const selectAttachmentForUser = (
  db: D1Database,
  attachmentId: string,
  conversationId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT * FROM attachments
      WHERE id = ? AND conversation_id = ? AND uploader_user_id = ?
      LIMIT 1`
    )
    .bind(attachmentId, conversationId, userId)
    .first<AttachmentRow>();

export const selectCompletedAttachmentForMember = (
  db: D1Database,
  attachmentId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT attachments.*
      FROM attachments
      INNER JOIN conversation_members
        ON conversation_members.conversation_id = attachments.conversation_id
      INNER JOIN conversations
        ON conversations.id = attachments.conversation_id
      WHERE attachments.id = ?
        AND conversation_members.user_id = ?
        AND conversations.deleted_at IS NULL
        AND attachments.completed_at IS NOT NULL
        AND attachments.created_at >= conversation_members.created_at
        AND (
          conversation_members.removed_at IS NULL
          OR (
            conversation_members.retain_history = 1
            AND attachments.created_at <= conversation_members.removed_at
          )
        )
      LIMIT 1`
    )
    .bind(attachmentId, userId)
    .first<AttachmentRow>();

export const completeAttachment = (
  db: D1Database,
  attachmentId: string,
  ciphertextSha256: string,
  completedAt: number
) =>
  db
    .prepare(
      `UPDATE attachments
      SET ciphertext_sha256 = ?, completed_at = ?
      WHERE id = ? AND completed_at IS NULL`
    )
    .bind(ciphertextSha256, completedAt, attachmentId)
    .run();

export const updateConversationMemberRetainHistory = (
  db: D1Database,
  conversationId: string,
  userId: string,
  removedAt: number,
  retainHistory: number
) =>
  db
    .prepare(
      `UPDATE conversation_members
      SET removed_at = ?, retain_history = ?
      WHERE conversation_id = ? AND user_id = ? AND removed_at IS NULL`
    )
    .bind(removedAt, retainHistory, conversationId, userId)
    .run();

export const updateConversationAllowRetainHistory = (
  db: D1Database,
  conversationId: string,
  allow: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET allow_retain_history_on_leave = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(allow, Date.now(), conversationId)
    .run();

export const updateConversationScreenshotProtection = (
  db: D1Database,
  conversationId: string,
  enabled: number
) =>
  db
    .prepare(
      `UPDATE conversations
      SET screenshot_protection_enabled = ?, updated_at = ?
      WHERE id = ? AND deleted_at IS NULL`
    )
    .bind(enabled, Date.now(), conversationId)
    .run();

export const upsertScreenshotDisableApproval = (
  db: D1Database,
  conversationId: string,
  requestedByUserId: string,
  requestedAt: number
) =>
  db
    .prepare(
      `INSERT INTO screenshot_disable_approvals (
        conversation_id, requested_by_user_id, requested_at
      ) VALUES (?, ?, ?)
      ON CONFLICT(conversation_id) DO NOTHING`
    )
    .bind(conversationId, requestedByUserId, requestedAt)
    .run();

export const selectScreenshotDisableApproval = (db: D1Database, conversationId: string) =>
  db
    .prepare(
      `SELECT conversation_id, requested_by_user_id, requested_at
      FROM screenshot_disable_approvals
      WHERE conversation_id = ?
      LIMIT 1`
    )
    .bind(conversationId)
    .first<{ conversation_id: string; requested_by_user_id: string; requested_at: number }>();

export const deleteScreenshotDisableApproval = (db: D1Database, conversationId: string) =>
  db
    .prepare("DELETE FROM screenshot_disable_approvals WHERE conversation_id = ?")
    .bind(conversationId)
    .run();

export const listConversationMembersIncludingRetained = (db: D1Database, conversationId: string) =>
  db
    .prepare(
      `SELECT
        conversation_members.*,
        users.email AS email,
        users.display_name AS display_name,
        users.contact_code AS contact_code,
        users.is_guest AS is_guest
      FROM conversation_members
      INNER JOIN users ON users.id = conversation_members.user_id
      WHERE conversation_members.conversation_id = ?
        AND users.disabled_at IS NULL
      ORDER BY conversation_members.created_at ASC`
    )
    .bind(conversationId)
    .all<ConversationMemberRow>();

export const selectConversationMemberIncludingRetained = (
  db: D1Database,
  conversationId: string,
  userId: string
) =>
  db
    .prepare(
      `SELECT * FROM conversation_members
      WHERE conversation_id = ? AND user_id = ?
      LIMIT 1`
    )
    .bind(conversationId, userId)
    .first<ConversationMemberRow>();
