ALTER TABLE friendships
    ADD COLUMN IF NOT EXISTS remark VARCHAR(64);

CREATE INDEX IF NOT EXISTS ix_friendships_user_remark ON friendships (user_id, remark);
