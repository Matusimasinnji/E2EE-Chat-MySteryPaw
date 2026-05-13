PRAGMA foreign_keys = ON;

ALTER TABLE conversations ADD COLUMN avatar_url TEXT;
ALTER TABLE conversations ADD COLUMN kind TEXT NOT NULL DEFAULT 'direct';
ALTER TABLE conversations ADD COLUMN current_key_version INTEGER;

ALTER TABLE conversation_members ADD COLUMN temp_alias INTEGER;

CREATE TABLE IF NOT EXISTS conversation_key_versions (
  conversation_id TEXT NOT NULL,
  version INTEGER NOT NULL,
  created_by_user_id TEXT NOT NULL,
  created_by_device_id TEXT,
  reason TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (conversation_id, version),
  FOREIGN KEY (conversation_id) REFERENCES conversations(id),
  FOREIGN KEY (created_by_user_id) REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS conversation_key_envelopes (
  id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL,
  key_version INTEGER NOT NULL,
  recipient_user_id TEXT NOT NULL,
  recipient_device_id TEXT NOT NULL,
  recipient_key_id TEXT,
  sender_user_id TEXT NOT NULL,
  sender_device_id TEXT,
  encrypted_group_key TEXT NOT NULL,
  algorithm TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id),
  FOREIGN KEY (recipient_user_id) REFERENCES users(id),
  FOREIGN KEY (recipient_device_id) REFERENCES devices(id),
  FOREIGN KEY (sender_user_id) REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS conversation_events (
  id TEXT PRIMARY KEY,
  conversation_id TEXT NOT NULL,
  actor_user_id TEXT,
  event_type TEXT NOT NULL,
  target_user_id TEXT,
  key_version INTEGER,
  created_at INTEGER NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id),
  FOREIGN KEY (actor_user_id) REFERENCES users(id),
  FOREIGN KEY (target_user_id) REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS temporary_rooms (
  conversation_id TEXT PRIMARY KEY,
  room_code_hash TEXT NOT NULL UNIQUE,
  closes_at INTEGER NOT NULL,
  max_members INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  closed_at INTEGER,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id)
);

ALTER TABLE messages ADD COLUMN key_version INTEGER;

CREATE INDEX IF NOT EXISTS idx_conversation_members_conversation_role ON conversation_members(conversation_id, role, removed_at);
CREATE INDEX IF NOT EXISTS idx_conversation_key_envelopes_recipient ON conversation_key_envelopes(recipient_user_id, recipient_device_id, key_version);
CREATE INDEX IF NOT EXISTS idx_conversation_events_conversation_created ON conversation_events(conversation_id, created_at);
CREATE INDEX IF NOT EXISTS idx_temporary_rooms_code_hash ON temporary_rooms(room_code_hash);
CREATE INDEX IF NOT EXISTS idx_temporary_rooms_closes ON temporary_rooms(closes_at, closed_at);
