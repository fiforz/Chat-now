ALTER TABLE users
    ADD COLUMN IF NOT EXISTS qq_number VARCHAR(32);

ALTER TABLE users
    ADD COLUMN IF NOT EXISTS phone_number VARCHAR(32);

CREATE UNIQUE INDEX IF NOT EXISTS ix_users_qq_number_unique
    ON users (qq_number)
    WHERE qq_number IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ix_users_phone_number_unique
    ON users (phone_number)
    WHERE phone_number IS NOT NULL;
