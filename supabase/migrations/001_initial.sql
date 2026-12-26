CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE trucks (
    device_id TEXT PRIMARY KEY,
    mqtt_username TEXT UNIQUE NOT NULL,
    name TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE truck_stop_days (
    truck_id TEXT NOT NULL REFERENCES trucks(device_id) ON DELETE CASCADE,
    date DATE NOT NULL,
    version INTEGER NOT NULL,
    stop_id TEXT NOT NULL,
    name TEXT NOT NULL,
    lat DOUBLE PRECISION NOT NULL CHECK (lat >= -90 AND lat <= 90),
    lon DOUBLE PRECISION NOT NULL CHECK (lon >= -180 AND lon <= 180),
    radius_m DOUBLE PRECISION NOT NULL DEFAULT 40 CHECK (radius_m >= 0),
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'done', 'missed')),
    completed_at TIMESTAMPTZ,
    PRIMARY KEY (truck_id, date, stop_id)
);

CREATE TABLE readings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    device_id TEXT NOT NULL REFERENCES trucks(device_id),
    ts BIGINT NOT NULL,
    stop_id TEXT NOT NULL,
    lat DOUBLE PRECISION NOT NULL CHECK (lat >= -90 AND lat <= 90),
    lon DOUBLE PRECISION NOT NULL CHECK (lon >= -180 AND lon <= 180),
    gps_accuracy_m DOUBLE PRECISION NOT NULL CHECK (gps_accuracy_m >= 0),
    dry_weight_kg DOUBLE PRECISION NOT NULL,
    dry_status SMALLINT NOT NULL CHECK (dry_status >= 0 AND dry_status <= 255),
    wet_weight_kg DOUBLE PRECISION NOT NULL,
    wet_status SMALLINT NOT NULL CHECK (wet_status >= 0 AND wet_status <= 255),
    gas_raw JSONB NOT NULL,
    mixed BOOLEAN NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (device_id, ts)
);

CREATE TABLE audit_log (
    id BIGSERIAL PRIMARY KEY,
    actor UUID,
    action TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id TEXT,
    details JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE trucks ENABLE ROW LEVEL SECURITY;
ALTER TABLE truck_stop_days ENABLE ROW LEVEL SECURITY;
ALTER TABLE readings ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;
