-- 0007: direct-chat screenshot protection disable approval
CREATE TABLE IF NOT EXISTS screenshot_disable_approvals (
  conversation_id TEXT PRIMARY KEY,
  requested_by_user_id TEXT NOT NULL,
  requested_at INTEGER NOT NULL,
  FOREIGN KEY (conversation_id) REFERENCES conversations(id),
  FOREIGN KEY (requested_by_user_id) REFERENCES users(id)
);
