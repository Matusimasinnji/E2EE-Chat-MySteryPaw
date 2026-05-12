ALTER TABLE users ADD COLUMN contact_code TEXT;
ALTER TABLE users ADD COLUMN is_guest INTEGER NOT NULL DEFAULT 0;

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_contact_code
  ON users(contact_code)
  WHERE contact_code IS NOT NULL;
