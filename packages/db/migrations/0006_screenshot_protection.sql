-- 0006: conversation screenshot protection setting
-- Group owner or direct-chat member can enable screenshot/recording protection for both sides.

ALTER TABLE conversations ADD COLUMN screenshot_protection_enabled INTEGER NOT NULL DEFAULT 0;
