-- 0005: exit-with-history + owner settings
-- Allows members to leave a group while optionally retaining local chat history.
-- Group owner can configure whether members are allowed to retain history on leave.

-- Track whether a member who left chose to retain chat history
ALTER TABLE conversation_members ADD COLUMN retain_history INTEGER NOT NULL DEFAULT 0;

-- Group-level settings (owner-configured)
-- Currently only 'allow_retain_history_on_leave', but key-value pattern allows future extension.
ALTER TABLE conversations ADD COLUMN allow_retain_history_on_leave INTEGER NOT NULL DEFAULT 0;
