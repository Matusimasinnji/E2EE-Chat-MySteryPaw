PRAGMA foreign_keys = ON;

ALTER TABLE device_keys ADD COLUMN key_signature TEXT;

ALTER TABLE conversations ADD COLUMN first_message_at INTEGER;
ALTER TABLE conversations ADD COLUMN last_message_at INTEGER;
ALTER TABLE conversations ADD COLUMN message_count INTEGER NOT NULL DEFAULT 0;

CREATE INDEX IF NOT EXISTS idx_prekeys_consume
  ON prekeys(user_id, device_id, used_at, created_at);

CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_client_idempotency
  ON messages(conversation_id, sender_user_id, client_message_id)
  WHERE client_message_id IS NOT NULL;
