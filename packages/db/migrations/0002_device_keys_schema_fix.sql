PRAGMA foreign_keys = OFF;

DROP TABLE IF EXISTS device_keys_schema_fix_0002;

ALTER TABLE device_keys RENAME TO device_keys_legacy_0002;

CREATE TABLE device_keys (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  identity_public_key TEXT NOT NULL,
  identity_algorithm TEXT NOT NULL,
  encryption_public_key TEXT NOT NULL,
  encryption_algorithm TEXT NOT NULL,
  public_fingerprint TEXT NOT NULL,
  is_active INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  revoked_at INTEGER,
  FOREIGN KEY (device_id) REFERENCES devices(id),
  FOREIGN KEY (user_id) REFERENCES users(id)
);

INSERT INTO device_keys (
  id,
  user_id,
  device_id,
  identity_public_key,
  identity_algorithm,
  encryption_public_key,
  encryption_algorithm,
  public_fingerprint,
  is_active,
  created_at,
  revoked_at
)
SELECT
  'key_' || CAST(created_at AS TEXT) || '_' || lower(hex(randomblob(8))) AS id,
  user_id,
  device_id,
  identity_public_key,
  identity_algorithm,
  encryption_public_key,
  encryption_algorithm,
  'legacy-' || lower(substr(hex(encryption_public_key), 1, 24)) AS public_fingerprint,
  CASE WHEN active_rank = 1 THEN 1 ELSE 0 END AS is_active,
  created_at,
  CASE WHEN active_rank = 1 THEN NULL ELSE created_at END AS revoked_at
FROM (
  SELECT
    user_id,
    device_id,
    identity_public_key,
    identity_algorithm,
    encryption_public_key,
    encryption_algorithm,
    created_at,
    ROW_NUMBER() OVER (
      PARTITION BY device_id
      ORDER BY created_at DESC
    ) AS active_rank
  FROM device_keys_legacy_0002
);

DROP TABLE device_keys_legacy_0002;

CREATE INDEX IF NOT EXISTS idx_device_keys_user ON device_keys(user_id);
CREATE INDEX IF NOT EXISTS idx_device_keys_device_active ON device_keys(device_id, is_active);
CREATE INDEX IF NOT EXISTS idx_device_keys_device_created ON device_keys(device_id, created_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_device_keys_one_active_per_device
  ON device_keys(device_id)
  WHERE is_active = 1 AND revoked_at IS NULL;

PRAGMA foreign_keys = ON;
