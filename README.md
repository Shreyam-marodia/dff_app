# WasteKMC

WasteKMC connects an ESP32-S3 BLE truck device to an Android Flutter driver app,
a FastAPI HTTPS backend, and Supabase PostgreSQL.

```text
ESP32-S3 --BLE--> Android app --HTTPS--> FastAPI --SQL--> Supabase
```

The app uses the BLE/GPS behavior already in `lib/`. It queues readings locally,
authenticates with Supabase, and sends them to the backend over HTTPS.

## Repository layout

```text
.
|-- android/                    Android Flutter project
|-- assets/                     No runtime secrets
|-- backend/
|   |-- src/
|   |   |-- app.py              FastAPI routes
|   |   |-- auth.py             Supabase login, refresh, token verify
|   |   |-- config.py           Environment configuration
|   |   |-- db.py               Transactional PostgreSQL access
|   |   |-- models.py           Reading and stop payload schemas
|   |   |-- validation.py       UTC timestamp and geofence helpers
|   |   `-- main.py             Local Uvicorn entry point
|   |-- tests/
|   |-- .env.example
|   `-- requirements.txt
|-- lib/
|   |-- ble_*                   Existing BLE client and decoders
|   |-- gps_service.dart        Existing GPS checks
|   |-- reading_payload.dart    Exact backend reading JSON
|   |-- reading_queue.dart      SQLite queue with rejected status
|   |-- api_client.dart         HTTPS REST client
|   |-- auth_store.dart         Secure Supabase session storage
|   |-- http_queue_sync.dart    Queue retry and 401 refresh
|   |-- https_stop_sync.dart    Stop fetch and offline cache
|   |-- app_controller.dart     App lifecycle/controller
|   |-- screens/                Login, BLE, stops, reading
|   `-- main.dart
|-- supabase/migrations/
|   |-- 001_initial.sql
|   `-- 002_truck_auth.sql
|-- test/
`-- pubspec.yaml
```

## Architecture

### Android app

- Android-only Flutter app.
- BLE connection remains in `lib/ble_service.dart` and `lib/gatt_spec.dart`.
- GPS checks remain in `lib/gps_service.dart`.
- `lib/reading_payload.dart` is the exact REST payload.
- `lib/reading_queue.dart` stores readings before network use.
- `lib/http_queue_sync.dart` sends pending rows to HTTPS.
- `lib/https_stop_sync.dart` fetches today's stops and keeps the last local list.
- `flutter_secure_storage` stores the Supabase access/refresh tokens.

### Backend

- FastAPI + `asyncpg`.
- Supabase Auth access-token verification.
- Direct PostgreSQL connection to the Supabase Session pooler.
- No MQTT broker or MQTT dependency.
- Reading insert and stop-done update happen in one transaction.
- Duplicate `(device_id, ts)` inserts return success.

## HTTPS API

All three endpoints require `Authorization: Bearer <Supabase access token>`.

### POST `/api/readings`

Accepts the current reading payload:

```json
{
  "device_id": "1CDBD443ED20",
  "ts": 1760000000,
  "lat": 12.34,
  "lon": 56.78,
  "bins": {
    "dry": {"weight_kg": 182.336, "status": 0},
    "wet": {"weight_kg": 10.5, "status": 0}
  },
  "inspection": {
    "gas_raw": [1, 2, 3],
    "mixed": false
  },
  "stop_id": "stop-1",
  "gps_accuracy_m": 4.2
}
```

The signed-in truck account must be linked to `device_id`. Invalid payload,
stop, or geofence values return 4xx with a clear reason. Duplicate readings
return success.

### GET `/api/stops`

Returns today's UTC stop list for the signed-in truck:

```json
{
  "date": "2026-12-27",
  "stops": [
    {
      "stop_id": "stop-1",
      "lat": 0.0,
      "lon": 0.0,
      "radius_m": 50,
      "status": "pending"
    }
  ]
}
```

### POST `/api/trucks/{device_id}/stops`

Admin role only. Saves the supplied stop list to `truck_stop_days`. It does
not publish MQTT messages.

## Supabase setup

Apply:

- `supabase/migrations/001_initial.sql`
- `supabase/migrations/002_truck_auth.sql`

The second migration removes the old `mqtt_username` column and adds:

```text
trucks.auth_user_id -> auth.users.id
```

Manual Supabase steps:

1. Create one Supabase Auth user for each truck.
2. Set the truck user's `app_metadata.role` to `truck` if role metadata is used.
3. Update the matching `trucks` row:

```sql
UPDATE trucks
SET auth_user_id = '<truck-auth-user-uuid>'
WHERE device_id = '<12-HEX-DEVICE-ID>';
```

4. Create an admin Supabase Auth user.
5. Set the admin user's `app_metadata.role` to `admin`.
6. Confirm the admin user can call `POST /api/trucks/{device_id}/stops`.

The backend uses `app_metadata.role`, not user-editable `user_metadata`.

## Backend environment

Copy `backend/.env.example` to `backend/.env`.

Use the Supabase Session pooler string:

```env
DATABASE_URL=postgresql://postgres.[PROJECT_REF]:[DATABASE_PASSWORD]@aws-0-[REGION].pooler.supabase.com:5432/postgres?sslmode=require
SUPABASE_URL=https://[PROJECT_REF].supabase.co
SUPABASE_ANON_KEY=[SUPABASE_PUBLIC_OR_PUBLISHABLE_KEY]
BIND_HOST=127.0.0.1
BIND_PORT=8080
```

The database password is the Supabase database password, not an API key.

## Run the backend locally

```powershell
cd backend
python -m pip install -r requirements.txt
python -m src.main
```

Health check:

```powershell
curl.exe http://127.0.0.1:8080/healthz
```

## Render deployment

Create a Render Web Service from this repository:

- Runtime: Python
- Root directory: `backend`
- Build command:

```text
pip install -r requirements.txt
```

- Start command:

```text
uvicorn src.app:app --host 0.0.0.0 --port $PORT
```

Set these Render environment variables:

```text
DATABASE_URL
SUPABASE_URL
SUPABASE_ANON_KEY
```

Use HTTPS for the Render URL. The Android app receives that URL at build time.

## Android app

The app login screen asks for the truck's Supabase email/password. The
access and refresh tokens are kept in `flutter_secure_storage`.

Build with the HTTPS backend URL:

```powershell
flutter build apk --debug ^
  --dart-define=WASTE_KMC_API_BASE_URL=https://your-render-service.onrender.com
```

The app:

1. Logs in and stores the Supabase session.
2. Refreshes an expired token or retries after a 401.
3. Connects to the truck over BLE.
4. Fetches today's stops from `GET /api/stops`.
5. Keeps the last stop list in SQLite for offline use.
6. Saves a reading to SQLite before sending.
7. Deletes it only after a success response.
8. Retries network/5xx errors at app start, on reconnect, and periodically.
9. Marks validation failures rejected and shows the reason without retrying.

## Queue states

`queued_readings` now contains:

- `status = pending` — retryable
- `status = rejected` — validation failure, not retried
- `reject_reason` — clear API validation reason

The queue remains deduplicated by `(device_id, ts)`.

## Tests

Flutter:

```powershell
flutter analyze
flutter test
```

Backend:

```powershell
cd backend
python -m pytest -q
```

## Security

- Never commit `backend/.env`.
- Never put the Supabase secret/service-role key in the Flutter app.
- Use the public/publishable key only for Supabase Auth calls.
- HTTPS is required for `WASTE_KMC_API_BASE_URL`.
- The backend verifies Supabase access tokens.
- Truck ownership is enforced through `trucks.auth_user_id`.
- Admin stop management requires `app_metadata.role = admin`.

## Remaining work

- Add integration tests against real Supabase and Render.
- Test against the real ESP32-S3 board.
- Build the optional Flutter web admin.
