# WasteKMC

WasteKMC connects an ESP32-S3 BLE truck device to an Android Flutter driver app,
a FastAPI HTTPS backend, and Supabase PostgreSQL.

```text
ESP32-S3 --BLE--> Android app --HTTPS--> FastAPI --SQL--> Supabase
```

The app uses the BLE/GPS behavior already in `lib/`. It queues readings locally,
logs in with a truck account, and sends them to the backend over HTTPS.

## Repository layout

```text
.
|-- android/                    Android Flutter project
|-- assets/                     No runtime secrets
|-- backend/
|   |-- src/
|   |   |-- app.py              FastAPI routes
|   |   |-- auth.py             Argon2id account auth and token service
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
|   |-- auth_store.dart         Secure access/refresh token storage
|   |-- http_queue_sync.dart    Queue retry and 401 refresh
|   |-- https_stop_sync.dart    Stop fetch and offline cache
|   |-- app_controller.dart     App lifecycle/controller
|   |-- screens/                Login, BLE, stops, reading
|   |-- route_service.dart      Valhalla routes with encoded-geometry fallback
|   |-- screens/home_screen.dart Logged-in app shell and queue overview
|   `-- screens/route_stop_screen.dart Map/list route view
|   `-- main.dart
|-- supabase/migrations/
|   |-- 001_initial.sql
|   |-- 002_truck_auth.sql       Legacy migration
|   |-- 003_accounts.sql         Custom accounts and refresh tokens
|   `-- 004_unique_stop_ids.sql  Global stop ID uniqueness
|-- test/
`-- pubspec.yaml
```

## Architecture

### Android app

- Android-only Flutter app.
- BLE connection remains in `lib/ble_service.dart` and `lib/gatt_spec.dart`.
- The BLE screen includes a driver-facing Start-of-day tare for both bins. It
  reads the device's tare status, writes tare commands with response, shows a
  per-bin spinner with a 15-second timeout, and reports busy, unstable, sensor
  fault, and bin-not-empty results.
- A debug-only calibration screen is controlled by
  `lib/debug/debug_flags.dart`. It supports quick calibration and multi-point
  clear/add/solve/restore commands, displays calibration state, point count,
  scale, RMS residual, and checks the calibrated weight against the entered
  mass. Calibration notifications are subscribed only while that screen is
  open.
- GPS checks remain in `lib/gps_service.dart`.
- `lib/reading_payload.dart` is the exact REST payload.
- `lib/reading_queue.dart` stores readings before network use.
- `lib/http_queue_sync.dart` sends pending rows to HTTPS.
- `lib/https_stop_sync.dart` fetches today's stops and keeps the last local list.
- `flutter_secure_storage` stores the custom access/refresh tokens.
- Login opens the app shell immediately; BLE is optional until a live reading is
  captured.
- `flutter_map` displays stops, geofence circles, the driver's GPS position,
  and a route to the selected stop using OpenStreetMap tiles.
- Valhalla road routing is used when online with the `truck` costing profile;
  encoded OSRM-format geometry is decoded for the map preview and the app falls
  back to a straight line when routing is unavailable.
- Native navigation starts with a camera lookahead of speed × 45 seconds,
  clamped to 300 m–2 km. Its 512-pixel zoom formula uses the logical map
  height and clamps zoom to 14–18, with smooth changes limited to 0.5 zoom per
  update.
- The selected route is prefetched into a bounded MapLibre offline region with
  1 km route padding, zoom levels 14–18, and a 2,000-tile cap. The actual tile
  count is logged before download; regions above the cap are skipped. The old
  region is removed only when its stop/geometry key changes or the stop is
  completed. The key inputs are `stop_id`, the SHA-256 hash of the route
  geometry rounded to five decimal places, zoom `14..18`, and 1,000 m padding.
  Matching keys reuse the existing region, including while it downloads; live
  GPS is not separately included in the key.
- Native navigation shows floating ETA, remaining-distance, and speed bubbles
  in a translucent 120 dp card at the top-right, below the status bar. They
  remain `--` until real navigation progress is received. Start/Cancel/End stay
  in a bottom bar above the Android navigation bar.
- The navigation overlay stores the status-bar and navigation-bar insets. The
  bottom bar applies the navigation-bar inset as padding and margin, and the
  MapLibre map is padded with the measured bottom-bar height plus the system
  insets so the driver's location arrow remains visible. Each update logs
  `navigation map padding: top=<t> bottom=<b> barHeight=<h>`.
- After the native navigation view is initialized, its hierarchy is inspected
  once for a library bottom sheet. Any detected sheet logs its class, id, peek
  height, state, and whether it overlaps the custom bottom bar.
- Native Android turn-by-turn navigation is launched through the
  `wastekmc/navigation` MethodChannel. It uses the same Valhalla base URL,
  MapLibre Navigation 5.0.1, voice guidance, and off-route detection.
- The native navigation route is passed through `NavigationViewOptions.directionsRoute`
  and drawn by MapLibre Navigation's own `NavigationView.drawRoute` renderer.
  The diagnostic logs identify its route layer as
  `mapbox-navigation-route-layer` and source as
  `mapbox-navigation-route-source`; shield and waypoint IDs are also logged.
  The route is reapplied after every loaded style. Only the Cancel button may
  cancel preparation; configuration changes retain the route request and
  restore the saved route and key.
- `url_launcher` opens external turn-by-turn navigation for a selected stop.
- Launcher icons and Android splash screens are generated from the root
  `icon.png` using `flutter_launcher_icons` and `flutter_native_splash`.

### Backend

- FastAPI + `asyncpg`.
- Argon2id password verification and signed short-lived access tokens.
- Direct PostgreSQL connection to the Supabase Session pooler.
- No MQTT broker or MQTT dependency.
- Reading insert and stop-done update happen in one transaction.
- Duplicate `(device_id, ts)` inserts return success.

## HTTPS API

Truck API endpoints require `Authorization: Bearer <signed access token>`.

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

## Database setup

Apply:

- `supabase/migrations/001_initial.sql`
- `supabase/migrations/002_truck_auth.sql`
- `supabase/migrations/003_accounts.sql`
- `supabase/migrations/004_unique_stop_ids.sql`

Migration 003 creates `accounts` and hashed rotating refresh tokens, removes
`trucks.auth_user_id`, and enables RLS without public policies. Supabase is used
only as PostgreSQL; Supabase Auth is not used.

Manual Supabase steps:

1. Apply all four migrations in order.
2. Set `DATABASE_URL` to the Supabase Session pooler URI.
3. Run `python -m src.create_admin` from `backend` to create the first admin.
4. Use `/admin` to create truck accounts and manage stops. Truck IDs and
   usernames are generated by the backend; stop IDs are generated globally.

## Backend environment

Copy `backend/.env.example` to `backend/.env`.

Use the Supabase Session pooler string:

```env
DATABASE_URL=postgresql://postgres.[PROJECT_REF]:[DATABASE_PASSWORD]@aws-0-[REGION].pooler.supabase.com:5432/postgres?sslmode=require
AUTH_SIGNING_SECRET=[LONG_RANDOM_SIGNING_SECRET]
ACCESS_TOKEN_TTL_SECONDS=900
REFRESH_TOKEN_TTL_SECONDS=2592000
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
AUTH_SIGNING_SECRET
ACCESS_TOKEN_TTL_SECONDS
REFRESH_TOKEN_TTL_SECONDS
LOGIN_FAILURE_LIMIT
LOGIN_WINDOW_SECONDS
```

Use HTTPS for the Render URL. The Android app receives that URL at build time.

## Android app

The app login screen asks for the truck account username/password. The access
and refresh tokens are kept in `flutter_secure_storage`.

After login, the driver can immediately access the Stops/Map and queue views;
an ESP32-S3 connection is not required for browsing cached or freshly synced
stops. The BLE connection screen remains available from the app bar and can be
used to connect or disconnect at any time.

Only live sensor capture requires BLE, GPS, and geofence readiness. If the
driver opens a reading while disconnected, the Reading screen shows an inline
button to connect the ESP32-S3.

Readings accept a GPS fix when `(distance - accuracy) <= radius_m`, but fixes
with accuracy worse than 50 m are rejected with “GPS too weak, wait for a
better fix.” The default stop radius is 50 m. The Reading screen shows both
the measured distance and GPS accuracy. This geofence rule is enforced by both
the app and backend.

The Stops view includes:

- Map/list toggle with pending, done, and missed stop styling.
- Radius circles for every stop.
- Live GPS marker refreshed periodically.
- Selected-stop route line, with Valhalla road routing and offline straight-line
  fallback.
- External Google Maps navigation buttons.
- Native “Start Turn-by-Turn” navigation with GoogleLocationEngine on Android.

The Google Maps button first launches the installed Google Maps app with a
`google.navigation:q=<lat>,<lon>&mode=d` intent. If the app is not installed,
the native Android bridge opens the web fallback and Flutter shows a snackbar.

The Valhalla base URL is passed at build time to both Dart and native Android:

```powershell
flutter run --dart-define=WASTE_KMC_ROUTING_BASE_URL=https://your-routing-server
```

The request posts to `/route` with `costing: "truck"`, `format: "osrm"`,
`banner_instructions: true`, `voice_instructions: true`, and
`directions_options.language: "en-GB"`. The native Activity returns a
structured success, cancelled, or error result to Flutter. Route-fetch errors
leave the Flutter map preview available as a fallback.

Build with the HTTPS backend URL:

```powershell
flutter build apk --debug ^
  --dart-define=WASTE_KMC_API_BASE_URL=https://your-render-service.onrender.com
```

The app:

1. Logs in and stores the custom account session.
2. Restores encrypted session tokens at startup. Only an explicit 401/403 from
   refresh signs the driver out; network errors, timeouts, 5xx responses, and
   secure-storage read failures keep the session, cached stops, and queued
   readings while refresh retries use bounded backoff.
3. Fetches today's stops from `GET /api/stops` and keeps the last list in SQLite.
4. Lets the driver browse the route and queue status without BLE.
5. Connects to the truck over BLE when live telemetry is needed.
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

Build an Android debug APK after tests pass:

```powershell
flutter pub get
flutter build apk --debug --dart-define=WASTE_KMC_API_BASE_URL=https://your-render-service.onrender.com
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk`.

## Security

- Never commit `backend/.env`.
- Never put `AUTH_SIGNING_SECRET` in the Flutter app.
- HTTPS is required for `WASTE_KMC_API_BASE_URL`.
- The backend verifies its own signed access tokens and checks account activity
  on every request.
- Truck ownership is enforced through `accounts.device_id`.
- Admin browser sessions use Secure, HttpOnly, SameSite cookies and CSRF.

## Admin page

The FastAPI service serves the plain HTML/CSS/JavaScript admin page at
`/admin`. It uses Leaflet with OpenStreetMap attribution, supports truck
account management, date-filtered stop editing, place search, geolocation,
completed-stop locking, and IST readings.

## Manual deployment checklist

- Apply the four migrations in Supabase.
- Set the Render environment variables above and deploy the `backend` service.
- Run `python -m src.create_admin` once against the production database.
- Open `https://<render-service>/admin`, create truck accounts, and distribute
  each truck username/password securely.
