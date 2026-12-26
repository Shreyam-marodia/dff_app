ALTER TABLE trucks DROP COLUMN IF EXISTS mqtt_username;

ALTER TABLE trucks
    ADD COLUMN IF NOT EXISTS auth_user_id UUID UNIQUE
    REFERENCES auth.users(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS trucks_auth_user_id_idx
    ON trucks(auth_user_id);
