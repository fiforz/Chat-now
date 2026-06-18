CREATE TABLE IF NOT EXISTS uploaded_files (
    id BIGSERIAL PRIMARY KEY,
    owner_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    purpose VARCHAR(20) NOT NULL,
    file_type VARCHAR(20) NOT NULL,
    original_name VARCHAR(255) NOT NULL,
    storage_path VARCHAR(1000) NOT NULL,
    download_url VARCHAR(500) NOT NULL,
    mime_type VARCHAR(120),
    size_bytes BIGINT NOT NULL,
    expires_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_uploaded_files_owner_id ON uploaded_files (owner_id);
CREATE INDEX IF NOT EXISTS ix_uploaded_files_purpose ON uploaded_files (purpose);
CREATE INDEX IF NOT EXISTS ix_uploaded_files_expires_at ON uploaded_files (expires_at);
CREATE INDEX IF NOT EXISTS ix_uploaded_files_deleted_at ON uploaded_files (deleted_at);

ALTER TABLE messages
    ADD COLUMN IF NOT EXISTS attachment_id BIGINT REFERENCES uploaded_files(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS ix_messages_attachment_id ON messages (attachment_id);
