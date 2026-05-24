import type {
  ActiveSessionRow,
  AttachmentRow,
  ConversationEventRow,
  ConversationKeyEnvelopeRow,
  ConversationMemberKeyRow,
  ConversationMemberRow,
  ConversationRow,
  DeviceKeyRow,
  DeviceRow,
  MessageRow,
  TemporaryRoomRow,
  UserRow
} from "../db/queries";

type BoundValue = string | number | null;

type SessionRecord = {
  id: string;
  user_id: string;
  token_hash: string;
  user_agent_hash: string | null;
  ip_hash: string | null;
  created_at: number;
  expires_at: number;
  revoked_at: number | null;
};

type ConversationMemberRecord = {
  conversation_id: string;
  user_id: string;
  role: string;
  temp_alias: number | null;
  retain_history?: number;
  created_at: number;
  removed_at: number | null;
};

type AttachmentRecord = AttachmentRow;

const result = <T>(results: T[]): D1Result<T> =>
  ({
    results,
    success: true,
    meta: {
      duration: 0,
      changes: 0,
      last_row_id: 0,
      changed_db: false,
      size_after: 0,
      rows_read: results.length,
      rows_written: 0
    }
  }) as D1Result<T>;

const asString = (value: BoundValue | undefined) => {
  if (typeof value !== "string") {
    throw new Error("Expected string value.");
  }
  return value;
};

const asNumber = (value: BoundValue | undefined) => {
  if (typeof value !== "number") {
    throw new Error("Expected number value.");
  }
  return value;
};

const asNullableString = (value: BoundValue | undefined) => {
  if (value === null || typeof value === "string") {
    return value;
  }
  throw new Error("Expected nullable string value.");
};

const asNullableNumber = (value: BoundValue | undefined) => {
  if (value === null || typeof value === "number") {
    return value;
  }
  throw new Error("Expected nullable number value.");
};

class TestStatement {
  private values: BoundValue[] = [];

  constructor(
    private readonly db: TestD1Database,
    private readonly sql: string
  ) {}

  bind(...values: BoundValue[]) {
    this.values = values;
    return this;
  }

  async first<T>(): Promise<T | null> {
    const sql = this.sql.replace(/\s+/g, " ");

    if (sql.includes("SELECT * FROM users WHERE email")) {
      return (this.db.users.find((user) => user.email === this.values[0]) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM users WHERE contact_code")) {
      return (this.db.users.find((user) => user.contact_code === this.values[0]) ??
        null) as T | null;
    }

    if (sql.includes("SELECT * FROM users WHERE id")) {
      return (this.db.users.find((user) => user.id === this.values[0]) ?? null) as T | null;
    }

    if (sql.includes("FROM sessions") && sql.includes("INNER JOIN users")) {
      const tokenHash = asString(this.values[0]);
      const now = asNumber(this.values[1]);
      const session = this.db.sessions.find(
        (item) => item.token_hash === tokenHash && item.expires_at > now && item.revoked_at === null
      );
      if (!session) {
        return null;
      }
      const user = this.db.users.find((item) => item.id === session.user_id);
      if (!user) {
        return null;
      }
      const row = {
        session_id: session.id,
        user_id: user.id,
        email: user.email,
        display_name: user.display_name,
        contact_code: user.contact_code,
        is_guest: user.is_guest,
        disabled_at: user.disabled_at
      } satisfies ActiveSessionRow;
      return row as T;
    }

    if (sql.includes("SELECT * FROM devices") && sql.includes("WHERE id = ?")) {
      return (this.db.devices.find(
        (device) => device.id === this.values[0] && device.user_id === this.values[1]
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM device_keys") && sql.includes("WHERE id = ?")) {
      return (this.db.deviceKeys.find(
        (deviceKey) => deviceKey.id === this.values[0] && deviceKey.user_id === this.values[1]
      ) ?? null) as T | null;
    }

    if (sql.includes("JOIN conversation_members AS self_member")) {
      const userId = asString(this.values[0]);
      const peerUserId = asString(this.values[1]);
      const row = this.db.conversations
        .filter(
          (conversation) => conversation.kind === "direct" && conversation.deleted_at === null
        )
        .filter((conversation) => {
          const activeMembers = this.db.conversationMembers.filter(
            (member) => member.conversation_id === conversation.id && member.removed_at === null
          );
          return (
            activeMembers.length === 2 &&
            activeMembers.some((member) => member.user_id === userId) &&
            activeMembers.some((member) => member.user_id === peerUserId)
          );
        })
        .sort((a, b) => b.updated_at - a.updated_at)[0];
      return (row ?? null) as T | null;
    }

    if (sql.includes("SELECT conversations.*")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const allowsRetainedHistory = sql.includes("retain_history = 1");
      const member = this.db.conversationMembers.find((item) => {
        if (item.conversation_id !== conversationId || item.user_id !== userId) {
          return false;
        }
        if (item.removed_at === null) {
          return true;
        }
        return allowsRetainedHistory && item.retain_history === 1;
      });
      if (!member) {
        return null;
      }
      return (this.db.conversations.find(
        (conversation) => conversation.id === conversationId && conversation.deleted_at === null
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM conversations WHERE id")) {
      const conversationId = asString(this.values[0]);
      return (this.db.conversations.find(
        (conversation) => conversation.id === conversationId && conversation.deleted_at === null
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM conversation_members")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      return (this.db.conversationMembers.find(
        (member) =>
          member.conversation_id === conversationId &&
          member.user_id === userId &&
          member.removed_at === null
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM attachments")) {
      const attachmentId = asString(this.values[0]);
      const conversationId = asString(this.values[1]);
      const userId = asString(this.values[2]);
      return (this.db.attachments.find(
        (attachment) =>
          attachment.id === attachmentId &&
          attachment.conversation_id === conversationId &&
          attachment.uploader_user_id === userId
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT attachments.*")) {
      const attachmentId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const attachment = this.db.attachments.find(
        (item) => item.id === attachmentId && item.completed_at !== null
      );
      if (!attachment) {
        return null;
      }
      const member = this.db.conversationMembers.find(
        (item) =>
          item.conversation_id === attachment.conversation_id &&
          item.user_id === userId &&
          item.removed_at === null
      );
      const conversation = this.db.conversations.find(
        (item) => item.id === attachment.conversation_id && item.deleted_at === null
      );
      return member && conversation ? (attachment as T) : null;
    }

    if (sql.includes("SELECT COUNT(*) AS count")) {
      const conversationId = asString(this.values[0]);
      return {
        count: this.db.conversationMembers.filter(
          (member) => member.conversation_id === conversationId && member.removed_at === null
        ).length
      } as T;
    }

    if (sql.includes("FROM temporary_rooms") && sql.includes("room_code_hash")) {
      const roomCodeHash = asString(this.values[0]);
      const now = asNumber(this.values[1]);
      return (this.db.temporaryRooms.find(
        (room) =>
          room.room_code_hash === roomCodeHash && room.closes_at > now && room.closed_at === null
      ) ?? null) as T | null;
    }

    if (sql.includes("SELECT * FROM temporary_rooms WHERE conversation_id")) {
      const conversationId = asString(this.values[0]);
      return (this.db.temporaryRooms.find((room) => room.conversation_id === conversationId) ??
        null) as T | null;
    }

    return null;
  }

  async all<T>(): Promise<D1Result<T>> {
    const sql = this.sql.replace(/\s+/g, " ");

    if (sql.includes("SELECT id, email, display_name") && sql.includes("FROM users")) {
      const emailQuery = asString(this.values[0]).replaceAll("%", "");
      const requesterUserId = asString(this.values[1]);
      const limit = asNumber(this.values[2]);
      return result(
        this.db.users
          .filter(
            (user) =>
              user.disabled_at === null &&
              user.id !== requesterUserId &&
              user.email.includes(emailQuery)
          )
          .slice(0, limit)
          .map((user) => ({
            id: user.id,
            email: user.email,
            display_name: user.display_name,
            contact_code: user.contact_code,
            is_guest: user.is_guest
          })) as T[]
      );
    }

    if (sql.includes("SELECT * FROM devices")) {
      const userId = asString(this.values[0]);
      return result(this.db.devices.filter((device) => device.user_id === userId) as T[]);
    }

    if (sql.includes("SELECT conversations.*") && sql.includes("conversations.updated_at >")) {
      const userId = asString(this.values[0]);
      const since = asNumber(this.values.length >= 5 ? this.values[2] : this.values[1]);
      const limit = asNumber(this.values[this.values.length - 1]);
      const rows = this.db.conversationMembers
        .filter((member) => member.user_id === userId && member.removed_at === null)
        .flatMap((member) => {
          const conversation = this.db.conversations.find(
            (item) =>
              item.id === member.conversation_id &&
              item.deleted_at === null &&
              item.updated_at > since &&
              (item.kind !== "direct" ||
                item.created_by_user_id === userId ||
                this.db.messages.some(
                  (message) => message.conversation_id === item.id && message.deleted_at === null
                ))
          );
          return conversation ? [conversation] : [];
        })
        .sort((a, b) => b.updated_at - a.updated_at)
        .slice(0, limit);
      return result(rows as T[]);
    }

    if (sql.includes("SELECT messages.*") && sql.includes("messages.created_at > ?")) {
      const userId = asString(this.values[0]);
      const since = asNumber(this.values[1]);
      const limit = asNumber(this.values[2]);
      const memberships = this.db.conversationMembers.filter(
        (member) => member.user_id === userId && member.removed_at === null
      );
      const rows = this.db.messages
        .filter((message) => {
          const conversation = this.db.conversations.find(
            (item) => item.id === message.conversation_id
          );
          const membership = memberships.find(
            (member) => member.conversation_id === message.conversation_id
          );
          return (
            membership !== undefined &&
            conversation?.deleted_at === null &&
            message.deleted_at === null &&
            message.created_at >= membership.created_at &&
            message.created_at > since
          );
        })
        .sort((a, b) => a.created_at - b.created_at)
        .slice(0, limit);
      return result(rows as T[]);
    }

    if (sql.includes("SELECT messages.*") && sql.includes("conversation_members.user_id")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const limit = asNumber(this.values[2]);
      const membership = this.db.conversationMembers.find(
        (member) => member.conversation_id === conversationId && member.user_id === userId
      );
      return result(
        this.db.messages
          .filter(
            (message) =>
              message.conversation_id === conversationId &&
              message.deleted_at === null &&
              membership !== undefined &&
              message.created_at >= membership.created_at &&
              (membership.removed_at === null ||
                (membership.retain_history === 1 && message.created_at <= membership.removed_at))
          )
          .sort((a, b) => a.created_at - b.created_at)
          .slice(0, limit) as T[]
      );
    }

    if (sql.includes("SELECT * FROM messages")) {
      const conversationId = asString(this.values[0]);
      const limit = asNumber(this.values[1]);
      return result(
        this.db.messages
          .filter(
            (message) => message.conversation_id === conversationId && message.deleted_at === null
          )
          .sort((a, b) => a.created_at - b.created_at)
          .slice(0, limit) as T[]
      );
    }

    if (sql.includes("SELECT conversation_members.*")) {
      const conversationId = asString(this.values[0]);
      return result(
        this.db.conversationMembers
          .filter(
            (member) => member.conversation_id === conversationId && member.removed_at === null
          )
          .flatMap((member) => {
            const user = this.db.users.find(
              (item) => item.id === member.user_id && item.disabled_at === null
            );
            return user
              ? [
                  {
                    ...member,
                    display_name: user.display_name
                  } satisfies ConversationMemberRow
                ]
              : [];
          }) as T[]
      );
    }

    if (sql.includes("FROM conversation_key_envelopes")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const recipientDeviceId = asNullableString(this.values[2]);
      const sinceVersion = asNumber(this.values[4]);
      return result(
        this.db.keyEnvelopes
          .filter(
            (envelope) =>
              envelope.conversation_id === conversationId &&
              envelope.recipient_user_id === userId &&
              (recipientDeviceId === null || envelope.recipient_device_id === recipientDeviceId) &&
              envelope.key_version > sinceVersion
          )
          .sort((a, b) => a.key_version - b.key_version || a.created_at - b.created_at) as T[]
      );
    }

    if (
      sql.includes("SELECT conversation_events.*") &&
      sql.includes("conversation_events.created_at > ?")
    ) {
      const userId = asString(this.values[0]);
      const since = asNumber(this.values[1]);
      const limit = asNumber(this.values[2]);
      const rows = this.db.events
        .filter((event) => {
          const membership = this.db.conversationMembers.find(
            (member) =>
              member.conversation_id === event.conversation_id &&
              member.user_id === userId &&
              member.removed_at === null
          );
          const conversation = this.db.conversations.find(
            (item) => item.id === event.conversation_id
          );
          return (
            membership !== undefined &&
            conversation?.deleted_at === null &&
            event.created_at >= membership.created_at &&
            event.created_at > since
          );
        })
        .sort((a, b) => a.created_at - b.created_at)
        .slice(0, limit);
      return result(rows as T[]);
    }

    if (sql.includes("SELECT conversation_events.*")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const limit = asNumber(this.values[2]);
      const membership = this.db.conversationMembers.find(
        (member) => member.conversation_id === conversationId && member.user_id === userId
      );
      return result(
        this.db.events
          .filter(
            (event) =>
              event.conversation_id === conversationId &&
              membership !== undefined &&
              event.created_at >= membership.created_at &&
              (membership.removed_at === null ||
                (membership.retain_history === 1 && event.created_at <= membership.removed_at))
          )
          .sort((a, b) => a.created_at - b.created_at)
          .slice(0, limit) as T[]
      );
    }

    if (sql.includes("FROM users INNER JOIN devices")) {
      const userIds = new Set(this.values.map((value) => asString(value)));
      const rows = this.db.users
        .filter((user) => userIds.has(user.id) && user.disabled_at === null)
        .flatMap((user) =>
          this.db.devices
            .filter((device) => device.user_id === user.id && device.revoked_at === null)
            .flatMap((device) => {
              const deviceKey = this.db.deviceKeys.find(
                (item) =>
                  item.device_id === device.id && item.is_active === 1 && item.revoked_at === null
              );
              return deviceKey
                ? [
                    {
                      user_id: user.id,
                      display_name: user.display_name,
                      key_id: deviceKey.id,
                      device_id: device.id,
                      identity_public_key: deviceKey.identity_public_key,
                      identity_algorithm: deviceKey.identity_algorithm,
                      encryption_public_key: deviceKey.encryption_public_key,
                      encryption_algorithm: deviceKey.encryption_algorithm,
                      public_fingerprint: deviceKey.public_fingerprint,
                      key_signature: deviceKey.key_signature ?? null,
                      is_active: deviceKey.is_active,
                      created_at: deviceKey.created_at
                    } satisfies ConversationMemberKeyRow
                  ]
                : [];
            })
        );
      return result(rows as T[]);
    }

    if (sql.includes("SELECT users.id AS user_id")) {
      const conversationId = asString(this.values[0]);
      const rows = this.db.conversationMembers
        .filter((member) => member.conversation_id === conversationId && member.removed_at === null)
        .flatMap((member) => {
          const user = this.db.users.find(
            (item) => item.id === member.user_id && item.disabled_at === null
          );
          if (!user) {
            return [];
          }

          return this.db.devices
            .filter((device) => device.user_id === user.id && device.revoked_at === null)
            .flatMap((device) => {
              const deviceKey = this.db.deviceKeys.find(
                (item) =>
                  item.device_id === device.id && item.is_active === 1 && item.revoked_at === null
              );
              if (!deviceKey) {
                return [];
              }
              return [
                {
                  user_id: user.id,
                  display_name: user.display_name,
                  key_id: deviceKey.id,
                  device_id: device.id,
                  identity_public_key: deviceKey.identity_public_key,
                  identity_algorithm: deviceKey.identity_algorithm,
                  encryption_public_key: deviceKey.encryption_public_key,
                  encryption_algorithm: deviceKey.encryption_algorithm,
                  public_fingerprint: deviceKey.public_fingerprint,
                  key_signature: deviceKey.key_signature ?? null,
                  is_active: deviceKey.is_active,
                  created_at: deviceKey.created_at
                } satisfies ConversationMemberKeyRow
              ];
            });
        });
      return result(rows as T[]);
    }

    return result<T>([]);
  }

  async run(): Promise<D1Result<never>> {
    const sql = this.sql.replace(/\s+/g, " ");

    if (sql.includes("INSERT INTO users")) {
      this.db.users.push({
        id: asString(this.values[0]),
        email: asString(this.values[1]),
        display_name: asString(this.values[2]),
        password_hash: asString(this.values[3]),
        password_salt: asString(this.values[4]),
        password_algorithm: asString(this.values[5]),
        password_params_json: asString(this.values[6]),
        contact_code: asNullableString(this.values[7]),
        is_guest: asNumber(this.values[8]),
        created_at: asNumber(this.values[9]),
        updated_at: asNumber(this.values[10]),
        disabled_at: null
      });
    }

    if (sql.includes("INSERT INTO sessions")) {
      this.db.sessions.push({
        id: asString(this.values[0]),
        user_id: asString(this.values[1]),
        token_hash: asString(this.values[2]),
        user_agent_hash: asNullableString(this.values[3]),
        ip_hash: asNullableString(this.values[4]),
        created_at: asNumber(this.values[5]),
        expires_at: asNumber(this.values[6]),
        revoked_at: null
      });
    }

    if (sql.includes("INSERT INTO devices")) {
      this.db.devices.push({
        id: asString(this.values[0]),
        user_id: asString(this.values[1]),
        device_name: asString(this.values[2]),
        platform: asNullableString(this.values[3]),
        public_identity_key: asNullableString(this.values[4]),
        created_at: asNumber(this.values[5]),
        revoked_at: null
      });
    }

    if (sql.includes("INSERT INTO device_keys")) {
      const next = {
        id: asString(this.values[0]),
        device_id: asString(this.values[1]),
        user_id: asString(this.values[2]),
        identity_public_key: asString(this.values[3]),
        identity_algorithm: asString(this.values[4]),
        encryption_public_key: asString(this.values[5]),
        encryption_algorithm: asString(this.values[6]),
        public_fingerprint: asString(this.values[7]),
        key_signature:
          this.values.length > 9 ? asNullableString(this.values[8]) : null,
        is_active: 1,
        created_at: asNumber(this.values.length > 9 ? this.values[9] : this.values[8]),
        revoked_at: null
      } satisfies DeviceKeyRow;
      this.db.deviceKeys.push(next);
    }

    if (sql.includes("INSERT INTO conversations")) {
      this.db.conversations.push({
        id: asString(this.values[0]),
        title: asNullableString(this.values[1]),
        avatar_url: asNullableString(this.values[2]),
        kind: asString(this.values[3]),
        current_key_version: asNullableNumber(this.values[4]),
        created_by_user_id: asString(this.values[5]),
        created_at: asNumber(this.values[6]),
        updated_at: asNumber(this.values[7]),
        deleted_at: this.values[8] === null ? null : asNumber(this.values[8])
      });
    }

    if (sql.includes("INSERT OR IGNORE INTO conversation_members")) {
      const conversationId = asString(this.values[0]);
      const userId = asString(this.values[1]);
      const exists = this.db.conversationMembers.some(
        (item) => item.conversation_id === conversationId && item.user_id === userId
      );
      if (!exists) {
        this.db.conversationMembers.push({
          conversation_id: conversationId,
          user_id: userId,
          role: asString(this.values[2]),
          temp_alias: asNullableNumber(this.values[3]),
          retain_history: 0,
          created_at: asNumber(this.values[4]),
          removed_at: null
        });
      }
    }

    if (
      sql.includes("INSERT OR IGNORE INTO conversation_key_versions") ||
      sql.includes("INSERT INTO conversation_key_versions")
    ) {
      this.db.keyVersions.push({
        conversation_id: asString(this.values[0]),
        version: asNumber(this.values[1]),
        created_by_user_id: asString(this.values[2]),
        created_by_device_id: asNullableString(this.values[3]),
        reason: asString(this.values[4]),
        created_at: asNumber(this.values[5])
      });
    }

    if (sql.includes("INSERT INTO conversation_key_envelopes")) {
      this.db.keyEnvelopes.push({
        id: asString(this.values[0]),
        conversation_id: asString(this.values[1]),
        key_version: asNumber(this.values[2]),
        recipient_user_id: asString(this.values[3]),
        recipient_device_id: asString(this.values[4]),
        recipient_key_id: asNullableString(this.values[5]),
        sender_user_id: asString(this.values[6]),
        sender_device_id: asNullableString(this.values[7]),
        encrypted_group_key: asString(this.values[8]),
        algorithm: asString(this.values[9]),
        created_at: asNumber(this.values[10])
      });
    }

    if (sql.includes("INSERT INTO conversation_events")) {
      this.db.events.push({
        id: asString(this.values[0]),
        conversation_id: asString(this.values[1]),
        actor_user_id: asNullableString(this.values[2]),
        event_type: asString(this.values[3]),
        target_user_id: asNullableString(this.values[4]),
        key_version: asNullableNumber(this.values[5]),
        created_at: asNumber(this.values[6])
      });
    }

    if (sql.includes("INSERT INTO temporary_rooms")) {
      this.db.temporaryRooms.push({
        conversation_id: asString(this.values[0]),
        room_code_hash: asString(this.values[1]),
        closes_at: asNumber(this.values[2]),
        max_members: asNumber(this.values[3]),
        created_at: asNumber(this.values[4]),
        closed_at: asNullableNumber(this.values[5])
      });
    }

    if (sql.includes("INSERT INTO messages")) {
      this.db.messages.push({
        id: asString(this.values[0]),
        conversation_id: asString(this.values[1]),
        client_message_id: asNullableString(this.values[2]),
        sender_user_id: asString(this.values[3]),
        sender_device_id: asString(this.values[4]),
        ciphertext: asString(this.values[5]),
        nonce: asString(this.values[6]),
        header_json: asString(this.values[7]),
        key_version: asNullableNumber(this.values[8]),
        created_at: asNumber(this.values[9]),
        deleted_at: this.values[10] === null ? null : asNumber(this.values[10])
      });
    }

    if (sql.includes("INSERT INTO attachments")) {
      this.db.attachments.push({
        id: asString(this.values[0]),
        conversation_id: asString(this.values[1]),
        uploader_user_id: asString(this.values[2]),
        r2_object_key: asString(this.values[3]),
        byte_size: asNumber(this.values[4]),
        mime_hint: asNullableString(this.values[5]),
        ciphertext_sha256: null,
        created_at: asNumber(this.values[6]),
        completed_at: null
      });
    }

    if (sql.includes("UPDATE conversations") && sql.includes("first_message_at")) {
      const updatedAt = asNumber(this.values[0]);
      const firstMessageAt = asNumber(this.values[1]);
      const lastMessageAt = asNumber(this.values[2]);
      const conversationId = asString(this.values[3]);
      const conversation = this.db.conversations.find((item) => item.id === conversationId);
      if (conversation && conversation.deleted_at === null) {
        conversation.updated_at = updatedAt;
        conversation.first_message_at ??= firstMessageAt;
        conversation.last_message_at = lastMessageAt;
        conversation.message_count = (conversation.message_count ?? 0) + 1;
      }
    }

    if (sql.includes("UPDATE conversations SET updated_at") && !sql.includes("first_message_at")) {
      const updatedAt = asNumber(this.values[0]);
      const conversationId = asString(this.values[1]);
      const conversation = this.db.conversations.find((item) => item.id === conversationId);
      if (conversation && conversation.deleted_at === null) {
        conversation.updated_at = updatedAt;
      }
    }

    if (sql.includes("UPDATE conversations") && sql.includes("current_key_version")) {
      const keyVersion = asNumber(this.values[0]);
      const updatedAt = asNumber(this.values[1]);
      const conversationId = asString(this.values[2]);
      const conversation = this.db.conversations.find((item) => item.id === conversationId);
      if (conversation && conversation.deleted_at === null) {
        conversation.current_key_version = keyVersion;
        conversation.updated_at = updatedAt;
      }
    }

    if (sql.includes("UPDATE conversations") && sql.includes("SET deleted_at")) {
      const deletedAt = asNumber(this.values[0]);
      const conversationId = asString(this.values[2]);
      const conversation = this.db.conversations.find((item) => item.id === conversationId);
      if (conversation && conversation.deleted_at === null) {
        conversation.deleted_at = deletedAt;
        conversation.updated_at = asNumber(this.values[1]);
      }
    }

    if (sql.includes("UPDATE conversation_members") && sql.includes("SET removed_at")) {
      const removedAt = asNumber(this.values[0]);
      const hasRetainHistory = sql.includes("retain_history");
      const conversationId = asString(this.values[hasRetainHistory ? 2 : 1]);
      const userId = asString(this.values[hasRetainHistory ? 3 : 2]);
      const member = this.db.conversationMembers.find(
        (item) =>
          item.conversation_id === conversationId &&
          item.user_id === userId &&
          item.removed_at === null
      );
      if (member) {
        member.removed_at = removedAt;
        if (hasRetainHistory) {
          member.retain_history = asNumber(this.values[1]);
        }
      }
    }

    if (sql.includes("UPDATE conversation_members") && sql.includes("SET role")) {
      const role = asString(this.values[0]);
      const conversationId = asString(this.values[1]);
      const userId = asString(this.values[2]);
      const member = this.db.conversationMembers.find(
        (item) =>
          item.conversation_id === conversationId &&
          item.user_id === userId &&
          item.removed_at === null
      );
      if (member) {
        member.role = role;
      }
    }

    if (sql.includes("UPDATE sessions SET revoked_at")) {
      const revokedAt = asNumber(this.values[0]);
      const sessionId = asString(this.values[1]);
      const session = this.db.sessions.find((item) => item.id === sessionId);
      if (session) {
        session.revoked_at = revokedAt;
      }
    }

    if (sql.includes("UPDATE users SET display_name")) {
      const displayName = asString(this.values[0]);
      const updatedAt = asNumber(this.values[1]);
      const userId = asString(this.values[2]);
      const user = this.db.users.find((item) => item.id === userId && item.disabled_at === null);
      if (user) {
        user.display_name = displayName;
        user.updated_at = updatedAt;
      }
    }

    if (sql.includes("UPDATE users SET email")) {
      const email = asString(this.values[0]);
      const updatedAt = asNumber(this.values[1]);
      const userId = asString(this.values[2]);
      const user = this.db.users.find((item) => item.id === userId && item.disabled_at === null);
      if (user) {
        user.email = email;
        user.updated_at = updatedAt;
      }
    }

    if (sql.includes("UPDATE users") && sql.includes("password_hash")) {
      const userId = asString(this.values[5]);
      const user = this.db.users.find((item) => item.id === userId && item.disabled_at === null);
      if (user) {
        user.password_hash = asString(this.values[0]);
        user.password_salt = asString(this.values[1]);
        user.password_algorithm = asString(this.values[2]);
        user.password_params_json = asString(this.values[3]);
        user.updated_at = asNumber(this.values[4]);
      }
    }

    if (sql.includes("UPDATE device_keys SET is_active = 0")) {
      const revokedAt = asNumber(this.values[0]);
      const deviceId = asString(this.values[1]);
      for (const deviceKey of this.db.deviceKeys) {
        if (
          deviceKey.device_id === deviceId &&
          deviceKey.is_active === 1 &&
          deviceKey.revoked_at === null
        ) {
          deviceKey.is_active = 0;
          deviceKey.revoked_at = revokedAt;
        }
      }
    }

    if (
      sql.includes("UPDATE device_keys") &&
      (sql.includes("SET is_active = 1") || sql.includes("SET public_fingerprint"))
    ) {
      const hasSignatureRefresh = sql.includes("key_signature");
      const offset = hasSignatureRefresh ? 3 : 0;
      const publicFingerprint = hasSignatureRefresh ? asString(this.values[0]) : null;
      const keySignature = hasSignatureRefresh ? asNullableString(this.values[1]) : null;
      const createdAt = hasSignatureRefresh ? asNumber(this.values[2]) : null;
      const keyId = asString(this.values[offset]);
      const deviceId = asString(this.values[offset + 1]);
      const userId = asString(this.values[offset + 2]);
      const identityPublicKey = asString(this.values[offset + 3]);
      const encryptionPublicKey = asString(this.values[offset + 4]);
      const deviceKey = this.db.deviceKeys.find(
        (item) =>
          item.id === keyId &&
          item.device_id === deviceId &&
          item.user_id === userId &&
          item.identity_public_key === identityPublicKey &&
          item.encryption_public_key === encryptionPublicKey
      );
      if (deviceKey) {
        if (hasSignatureRefresh) {
          deviceKey.public_fingerprint = publicFingerprint ?? deviceKey.public_fingerprint;
          deviceKey.key_signature = keySignature;
          deviceKey.created_at = createdAt ?? deviceKey.created_at;
        }
        deviceKey.is_active = 1;
        deviceKey.revoked_at = null;
      }
    }

    if (sql.includes("UPDATE attachments")) {
      const ciphertextSha256 = asString(this.values[0]);
      const completedAt = asNumber(this.values[1]);
      const attachmentId = asString(this.values[2]);
      const attachment = this.db.attachments.find(
        (item) => item.id === attachmentId && item.completed_at === null
      );
      if (attachment) {
        attachment.ciphertext_sha256 = ciphertextSha256;
        attachment.completed_at = completedAt;
      }
    }

    return result<never>([]);
  }
}

export class TestD1Database {
  readonly users: UserRow[] = [];
  readonly sessions: SessionRecord[] = [];
  readonly devices: DeviceRow[] = [];
  readonly deviceKeys: DeviceKeyRow[] = [];
  readonly conversations: ConversationRow[] = [];
  readonly conversationMembers: ConversationMemberRecord[] = [];
  readonly keyVersions: Array<{
    conversation_id: string;
    version: number;
    created_by_user_id: string;
    created_by_device_id: string | null;
    reason: string;
    created_at: number;
  }> = [];
  readonly keyEnvelopes: ConversationKeyEnvelopeRow[] = [];
  readonly events: ConversationEventRow[] = [];
  readonly temporaryRooms: TemporaryRoomRow[] = [];
  readonly messages: MessageRow[] = [];
  readonly attachments: AttachmentRecord[] = [];

  prepare(sql: string) {
    return new TestStatement(this, sql);
  }

  async batch<T = unknown>(statements: Array<{ run: () => Promise<D1Result<T>> }>) {
    const results = [];
    for (const statement of statements) {
      results.push(await statement.run());
    }
    return results as D1Result<T>[];
  }

  asBinding(): D1Database {
    return {
      prepare: (sql: string) => this.prepare(sql),
      batch: (statements: Array<{ run: () => Promise<D1Result<unknown>> }>) =>
        this.batch(statements)
    } as unknown as D1Database;
  }
}

export const createTestEnv = (db: TestD1Database) => ({
  DB: db.asBinding(),
  ATTACHMENTS_BUCKET: {} as R2Bucket,
  CHAT_ROOMS: {
    idFromName: (name: string) => ({ name }) as unknown as DurableObjectId,
    get: () =>
      ({
        fetch: async () => new Response(null, { status: 204 })
      }) as unknown as DurableObjectStub
  } as unknown as DurableObjectNamespace,
  APP_ENV: "test",
  ALLOWED_ORIGINS: "http://localhost:8081,http://127.0.0.1:8081",
  COOKIE_SECURE: "false",
  TURNSTILE_ENABLED: "false",
  R2_BUCKET_NAME: "test-bucket",
  SESSION_TOKEN_SECRET: "test-session-secret-that-is-long-enough"
});
