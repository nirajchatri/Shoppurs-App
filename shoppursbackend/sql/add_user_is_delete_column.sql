-- Needed by production main auth login / delete-account.
-- Ignore error 1060 if the column already exists.
ALTER TABLE user_info ADD COLUMN IS_DELETE TINYINT(1) NOT NULL DEFAULT 0;
