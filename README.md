# WasteKMC

WasteKMC is a waste-collection truck system made up of:

1. An ESP32-S3 BLE peripheral.
2. An Android Flutter driver app.
3. A TLS Mosquitto MQTT broker.
4. A Python FastAPI backend.
5. A Supabase-hosted PostgreSQL database.
6. A future Flutter web admin application.

The repository currently contains the Android driver prototype, Python backend,
Supabase schema, and native Windows Mosquitto setup. The Flutter web admin,
full MQTT publishing from the driver app, and complete stop-management UI are
not implemented yet.

## Architecture

```text
ESP32-S3
   |
   | BLE GATT
   v
Android Flutter driver app
   |
   | MQTT over TLS, QoS 1
   v
Native Mosquitto broker
   |
   v
Python FastAPI backend
   |
   v
Supabase PostgreSQL
```

The backend currently exposes local HTTP REST endpoints for health checks and
Supabase password login. Production deployment should terminate HTTPS in
front of the backend. The intended admin application will call those endpoints.

## Repository layout

```text
.
|-- android/                    Android Flutter project
|-- backend/
|   |-- src/
|   |   |-- app.py              FastAPI application and lifespan
|   |   |-- auth.py             Supabase password login client
|   |   |-- config.py           Environment configuration
|   |   |-- db.py               asyncpg database access
|   |   |-- main.py             Uvicorn entry point
|   |   |-- models.py           Pydantic reading schema
|   |   |-- mqtt.py             TLS MQTT consumer
|   |   `-- validation.py       Topic, timestamp, and geofence validation
|   |-- tests/                  Backend unit tests
|   |-- .env.example            Environment template
|   `-- requirements.txt        Python dependencies
|-- infra/
|   |-- mosquitto/
|   |   |-- mosquitto.conf      Native Mosquitto configuration
|   |   |-- acl.example         Example topic ACL
|   |   `-- passwords.example   Password-file instructions
|   `-- setup_mosquitto.ps1     Generates certs, passwords, and ACL
|-- lib/
|   |-- ble_decoders.dart       Pure GATT byte decoders
|   |-- ble_service.dart        BLE scan/connect/notify/reconnect client
|   |-- ble_state_store.dart    Persisted mix-alert state
|   |-- database_helper.dart    SQLite schema and legacy log helpers
|   |-- gatt_spec.dart          WasteKMC UUID constants
|   |-- gps_service.dart        Permission, mock-location, and accuracy checks
|   |-- reading_payload.dart    MQTT payload model
|   |-- reading_queue.dart      SQLite offline reading queue
|   |-- sync_engine.dart        Legacy HTTP sync prototype
|   `-- main.dart               Current Flutter UI
|-- supabase/
|   |-- config.toml             Local Supabase CLI configuration
|   `-- migrations/
|       `-- 001_initial.sql     Tables and RLS enablement
|-- test/
|   |-- ble_decoders_test.dart
|   |-- ble_name_test.dart
|   |-- gps_service_test.dart
|   `-- reading_queue_test.dart
|-- pubspec.yaml                 Flutter dependencies
`-- README.md
```

## Current implementation status

### Implemented

- WasteKMC BLE UUID constants and MTU 247 request.
- BLE scan filter for the System service.
- BLE connect, service discovery, serial-number and firmware reads.
- Notifications for both sensor statuses, Mix alert, Sort done, and Device status.
- Initial reads for all required characteristics.
- Pure little-endian GATT decoders with unit tests.
- Automatic BLE reconnect attempt every three seconds after disconnect.
- Persisted Mix alert/Sort done state for detecting a missed sort confirmation.
- SQLite local queue with `(device_id, ts)` deduplication.
- GPS permission, accuracy, service-enabled, and mock-location checks.
- Python MQTT consumer with TLS and username/password authentication.
- MQTT topic/payload validation and Haversine stop geofence validation.
- PostgreSQL duplicate suppression with `ON CONFLICT`.
- Supabase password login proxy.
- Supabase migration for trucks, stop days, readings, and audit log.
- Native Windows Mosquitto setup script.

### Not yet wired or completed

- The Flutter app does not yet publish queued readings with `mqtt_client`.
- The Flutter app does not yet subscribe to retained stop lists.
- Stop selection, geofence button enablement, map display, and stop completion
  UI are not implemented.
- The Flutter web admin application does not exist.
- The backend currently exposes only health and login endpoints.
- The backend does not yet expose protected admin CRUD/dashboard endpoints.
- Supabase RLS is enabled, but no application policies are defined.
- The Flutter `SyncEngine` is a legacy HTTP prototype for an old Render API.
  It is separate from the new SQLite reading queue and is not the target MQTT
  synchronization path.
- The ESP32-S3 firmware is not in this repository and must not be rewritten.

## BLE GATT implementation

The GATT constants are in [lib/gatt_spec.dart](lib/gatt_spec.dart).

### Service UUIDs

| Service | UUID |
|---|---|
| DryBin | `26ec1000-2e0e-47e1-9c57-c94f837ea11a` |
| WetBin | `26ec2000-2e0e-47e1-9c57-c94f837ea11a` |
| Inspection | `26ec3000-2e0e-47e1-9c57-c94f837ea11a` |
| System | `26ec4000-2e0e-47e1-9c57-c94f837ea11a` |
| Device Information | `180a` |

The app filters scans on the System service UUID and displays devices as
`WasteKMC-XXXXXX`.

### Characteristics

| Characteristic | UUID | Format |
|---|---|---|
| Dry weight | `26ec1001-...` | signed 32-bit grams |
| Dry sensor status | `26ec1002-...` | uint8 bitfield |
| Wet weight | `26ec2001-...` | signed 32-bit grams |
| Wet sensor status | `26ec2002-...` | uint8 bitfield |
| Gas composition | `26ec3001-...` | 1-8 uint16 channels |
| Mix alert | `26ec3002-...` | uint8 enum |
| Sort done | `26ec3003-...` | uint16 counter |
| Device status | `26ec4001-...` | uint8 flags + uint16 battery mV |
| Serial Number | `2a25` | 12 uppercase hex characters |
| Firmware Revision | `2a26` | UTF-8 string |

All multi-byte GATT values are little-endian. The pure decode functions live in
[lib/ble_decoders.dart](lib/ble_decoders.dart).

The BLE client in [lib/ble_service.dart](lib/ble_service.dart):

1. Connects without a plugin-requested MTU.
2. Requests MTU 247.
3. Discovers services.
4. Reads Serial Number and Firmware Revision.
5. Enables notifications for both sensor statuses, Mix alert, Sort done, and
   Device status.
6. Reads initial values.
7. Reads weights and gas values.
8. Reconnects after disconnect.

The current UI in [lib/main.dart](lib/main.dart) is still a prototype and
does not expose every BLE snapshot value.

## Flutter driver app

The Flutter project is Android-focused. Its current dependencies are defined
in [pubspec.yaml](pubspec.yaml):

- `flutter_blue_plus` — BLE
- `sqflite` and `path` — local SQLite storage
- `geolocator` — GPS and mock-location detection
- `connectivity_plus` — network state
- `http` — legacy HTTP sync
- `google_maps_flutter` — existing map dependency

The target architecture also calls for `mqtt_client` and `flutter_map`, but
they are not yet added.

### Local database

[lib/database_helper.dart](lib/database_helper.dart) opens `telemetry.db`,
schema version 3:

| Table | Purpose |
|---|---|
| `load_cell_logs` | Legacy HTTP sync records |
| `ble_state` | Persisted Mix alert and Sort done state |
| `queued_readings` | New MQTT reading queue |

`queued_readings` uses `UNIQUE(device_id, ts)` to prevent duplicate queue
entries. The queue model is in [lib/reading_queue.dart](lib/reading_queue.dart).

The queue is designed to delete a reading only after broker acknowledgement.
That acknowledgment path is not yet connected to the Flutter MQTT client.

### GPS readiness

[lib/gps_service.dart](lib/gps_service.dart) checks:

- Location services enabled
- Runtime location permission
- Permanent permission denial
- Mock location flag
- GPS accuracy threshold, default 20 m

The current default accuracy threshold is 20 m.

### Reading payload

[lib/reading_payload.dart](lib/reading_payload.dart) creates JSON in the
format required by the backend:

```json
{
  "device_id": "1CDBD443ED20",
  "ts": 1760000000,
  "lat": 12.34,
  "lon": 56.78,
  "bins": {
    "dry": {
      "weight_kg": 182.336,
      "status": 0
    },
    "wet": {
      "weight_kg": 10.5,
      "status": 0
    }
  },
  "inspection": {
    "gas_raw": [1, 2, 3],
    "mixed": false
  },
  "stop_id": "stop-1",
  "gps_accuracy_m": 4.2
}
```

The intended MQTT topic is:

```text
WasteKMC/truck/<device_id>/data
```

The backend subscribes to:

```text
WasteKMC/truck/+/data
```

## Python backend

The backend is a FastAPI application using:

- `fastapi` — REST API
- `uvicorn` — ASGI server
- `paho-mqtt` — MQTT client
- `asyncpg` — PostgreSQL connection pool
- `httpx` — Supabase Auth HTTP calls
- `pydantic` — strict payload validation
- `python-dotenv` — local `.env` loading
- `pytest` — tests

### REST endpoints

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/healthz` | Health check |
| `POST` | `/api/auth/login` | Supabase password login |

The login endpoint returns the Supabase Auth response, including the access
token and refresh token. It currently has no protected admin routes.

### MQTT consumer

[backend/src/mqtt.py](backend/src/mqtt.py):

- Connects to Mosquitto using TLS.
- Requires a CA certificate.
- Uses username/password authentication.
- Subscribes to `WasteKMC/truck/+/data` at QoS 1.
- Parses the topic and payload.
- Rejects topic/payload device-ID mismatch.
- Loads the assigned stop for the truck and UTC date.
- Checks the GPS point against the stop radius using Haversine distance.
- Stores accepted readings.
- Uses database dedupe by `(device_id, ts)`.
- Marks the stop done only after a reading is inserted.

Rejected messages are logged and are not stored.

### Validation rules

[backend/src/models.py](backend/src/models.py) and
[backend/src/validation.py](backend/src/validation.py) enforce:

- Exact topic format.
- 12-character uppercase hexadecimal device ID.
- Positive epoch timestamp.
- Latitude `-90..90`.
- Longitude `-180..180`.
- Finite bin weights.
- Bin status integers `0..255`.
- 1-8 uint16 gas channels.
- Strict boolean values.
- Non-empty stop ID.
- Finite non-negative GPS accuracy.
- Assigned stop exists for that truck/date.
- GPS point lies within the stop radius.

The backend uses strict Pydantic types so booleans and integers are not
silently coerced.

## Supabase and PostgreSQL

The Supabase migration is
[supabase/migrations/001_initial.sql](supabase/migrations/001_initial.sql).

### Tables

| Table | Purpose |
|---|---|
| `trucks` | Truck device ID, MQTT username, name, active flag |
| `truck_stop_days` | Daily stop list, status, coordinates, radius |
| `readings` | Accepted MQTT readings |
| `audit_log` | Future admin action audit records |

`readings` has:

```text
UNIQUE(device_id, ts)
```

This is the backend duplicate suppression mechanism.

RLS is enabled on all four tables. The migration currently contains no policies,
so direct browser/service access must not be relied on until policies are
defined. The backend uses a direct PostgreSQL connection.

### Applying the migration

Run [supabase/migrations/001_initial.sql](supabase/migrations/001_initial.sql)
in the Supabase SQL Editor, or apply it with your preferred Supabase migration
workflow.

## Native Mosquitto broker

Mosquitto is configured in
[infra/mosquitto/mosquitto.conf](infra/mosquitto/mosquitto.conf).

It:

- Listens on TCP port 8883.
- Requires TLS 1.2 or newer.
- Disables anonymous access.
- Uses a password file.
- Uses an ACL file.
- Requires a CA, server certificate, and server private key.
- Persists retained messages to `infra/mosquitto/data`.

The configuration assumes the broker is started from the repository root.

### Required native tools

Install:

- Mosquitto for Windows, including `mosquitto_passwd`
- OpenSSL, or use OpenSSL from Git for Windows

### Generate credentials

From the repository root:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\infra\setup_mosquitto.ps1
```

For multiple trucks:

```powershell
.\infra\setup_mosquitto.ps1 `
  -TruckDeviceIds @("1CDBD443ED20", "2A3B4C5D6E7F")
```

The script creates:

```text
infra/mosquitto/passwords
infra/mosquitto/acl
infra/mosquitto/certs/ca.crt
infra/mosquitto/certs/server.crt
infra/mosquitto/certs/server.key
infra/mosquitto/certs/ca.key
```

The private keys and password file are ignored by Git.

### Start Mosquitto

From the repository root:

```powershell
mosquitto -c infra/mosquitto/mosquitto.conf -v
```

## Environment configuration

Copy the template:

```powershell
Copy-Item backend/.env.example backend/.env
```

Never commit `backend/.env`.

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | Supabase direct PostgreSQL URI |
| `BIND_HOST` | FastAPI bind address |
| `BIND_PORT` | FastAPI port |
| `MQTT_HOST` | Mosquitto hostname |
| `MQTT_PORT` | Mosquitto TLS port |
| `MQTT_USERNAME` | Mosquitto backend username |
| `MQTT_PASSWORD` | Mosquitto backend password |
| `MQTT_CLIENT_ID` | Unique MQTT client ID |
| `MQTT_CA_CERT` | Absolute path to `ca.crt` |
| `SUPABASE_URL` | Supabase project URL |
| `SUPABASE_ANON_KEY` | Public/publishable API key |

`DATABASE_URL` uses the Supabase database password, not a Supabase API key.
The public/publishable key is used for Supabase Auth. Do not place the
Supabase secret/service-role key in `backend/.env`.

Example placeholders:

```env
DATABASE_URL=postgresql://postgres:[DATABASE_PASSWORD]@db.[PROJECT_REF].supabase.co:5432/postgres?sslmode=require
BIND_HOST=127.0.0.1
BIND_PORT=8080
MQTT_HOST=localhost
MQTT_PORT=8883
MQTT_USERNAME=backend
MQTT_PASSWORD=[BACKEND_MQTT_PASSWORD]
MQTT_CLIENT_ID=wastekmc-backend
MQTT_CA_CERT=C:\path\to\ddf_app\infra\mosquitto\certs\ca.crt
SUPABASE_URL=https://[PROJECT_REF].supabase.co
SUPABASE_ANON_KEY=[SUPABASE_PUBLIC_OR_PUBLISHABLE_KEY]
```

If a database password contains special characters, URL-encode it.

## Run the backend

From the repository root:

```powershell
cd backend
python -m pip install -r requirements.txt
python -m src.main
```

The backend reads `backend/.env` through `python-dotenv`.

Health check:

```powershell
curl.exe http://127.0.0.1:8080/healthz
```

Login endpoint:

```powershell
curl.exe -X POST http://127.0.0.1:8080/api/auth/login `
  -H "Content-Type: application/json" `
  -d '{\"email\":\"admin@example.com\",\"password\":\"password\"}'
```

## Run the Flutter app

Use Flutter 3.50 or compatible, and Android SDK/platform tools.

```powershell
C:\Users\khush\flutter\bin\flutter.bat pub get
C:\Users\khush\flutter\bin\flutter.bat run
```

The Android manifest declares:

- Internet/network state
- Fine/coarse location
- Bluetooth scan/connect permissions

The app is currently a prototype. Real-board testing requires a physical
ESP32-S3 device and Android Bluetooth/location permissions.

## Tests

### Python backend

```powershell
cd backend
python -m pytest -q
```

Tests cover:

- Exact MQTT topic parsing
- Topic/device consistency
- Strict payload rejection
- Haversine distance
- UTC timestamp date conversion
- Supabase login response/error handling

### Flutter

```powershell
flutter test test/ble_decoders_test.dart
flutter test test/ble_name_test.dart
flutter test test/gps_service_test.dart
flutter test test/reading_queue_test.dart
```

Tests cover:

- Signed and unsigned little-endian GATT decoding
- Sensor/device status bitfields
- Gas channel decoding
- Serial number validation
- WasteKMC device-name formatting
- GPS mock/accuracy/permission behavior
- Reading payload round-trip
- Queue dedupe and acknowledgement deletion

## MQTT ACL model

The generated ACL gives:

### Backend user

```text
read  WasteKMC/truck/+/data
write WasteKMC/truck/+/stops
```

### Truck user

For a truck with device ID `1CDBD443ED20`:

```text
write WasteKMC/truck/1CDBD443ED20/data
read  WasteKMC/truck/1CDBD443ED20/stops
```

The truck must not have access to another truck's topics.

## Security notes

- Never commit `backend/.env`.
- Never commit Mosquitto passwords or private keys.
- Never expose the Supabase secret/service-role key to Flutter.
- Use the public/publishable Supabase key only in the backend's login proxy.
- Use a strong database password and MQTT passwords.
- Keep Mosquitto TLS enabled.
- The current Supabase RLS migration has no policies; define policies before
  exposing Supabase directly to a browser.
- The current backend login endpoint does not validate a JWT on protected
  admin routes because those routes do not exist yet.
- The current native setup uses a local CA and certificates; production
  deployment should use certificates issued for the real broker hostname.

## Known development gaps

The largest remaining work is:

1. Add `mqtt_client` to the Flutter app.
2. Wire reading queue enqueue and broker acknowledgement.
3. Subscribe to retained stop lists.
4. Add stop selection and geofence UI.
5. Build the Flutter web admin application.
6. Add protected backend admin endpoints and JWT verification.
7. Define Supabase RLS policies.
8. Add integration tests against real Mosquitto and Supabase.
9. Test against the real ESP32-S3 board.
