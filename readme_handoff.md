# MapLibre Navigation Integration Handoff

Repository: `C:\Users\khush\OneDrive\Documents\ddf\ddf_app`

## Current task and stopping point

The user requested a staged MapLibre Navigation Android v5.0.1 integration.
The current stage is Steps 1–2 only:

1. Android Gradle and manifest setup.
2. Kotlin Valhalla request, parser, cache, and parser tests.

The user later asked to continue, so the native bridge and Flutter navigation
service have now been implemented as described below.

The user supplied a real fixture at `test/fixtures/route_sample.json` and asked
that it not be edited. It is valid JSON containing one route, legs, and steps.
Its instruction keys are camelCase and must remain the contract:

- `bannerInstructions`
- `voiceInstructions`
- `ssmlAnnouncement`
- `distanceAlongGeometry`
- `voiceLocale`

The parser must not look for snake_case instruction keys.

## Library findings

MapLibre Navigation Android v5.0.1 was inspected before editing.

Resolved dependencies:

```kotlin
implementation("org.maplibre.navigation:navigation-core:5.0.1")
implementation("org.maplibre.navigation:navigation-ui-android:5.0.1")
implementation("org.maplibre.navigation:navigation-location-gms-android:5.0.1")
```

The library requires compileSdk 37 or later. The project originally used
compileSdk 36, so it was changed to 37 after Gradle reported the requirement.

The coordinate type used by the resolved MapLibre artifact is:

```kotlin
org.maplibre.spatialk.geojson.Position
```

`DirectionsResponse.fromJson(responseBody)` is available. `DirectionsRoute`
supports `copy(routeOptions = ...)`, and `RouteOptions` accepts coordinates,
profile, language, voice/banner instruction flags, and request metadata.

The user explicitly said not to use `NavigationLauncher`. The custom
`NavigationView`/`NavigationListener` Activity belongs to the later stage.

## Files changed

### `android/app/build.gradle.kts`

Changed:

- `compileSdk = 37`
- Java sourceCompatibility = 21
- Java targetCompatibility = 21
- `minSdk = 24`
- Kotlin `jvmTarget = JVM_21`
- No `jvmToolchain()` was added.

Added:

```kotlin
implementation("org.maplibre.navigation:navigation-core:5.0.1")
implementation("org.maplibre.navigation:navigation-ui-android:5.0.1")
implementation("org.maplibre.navigation:navigation-location-gms-android:5.0.1")
implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
testImplementation("junit:junit:4.13.2")
```

The test source set reads the shared fixture directory:

```kotlin
android.sourceSets.getByName("test").resources.srcDir("../../test/fixtures")
```

AGP, Gradle, and Kotlin versions were not changed:

- AGP 9.1.1
- Gradle 9.5.0
- Kotlin 2.3.20

The build prints existing Flutter/AGP/Kotlin deprecation warnings, but they are
not failures.

### `android/app/src/main/AndroidManifest.xml`

The manifest already had the required permissions:

- `INTERNET`
- `ACCESS_NETWORK_STATE`
- `ACCESS_FINE_LOCATION`
- `ACCESS_COARSE_LOCATION`

It also retains the existing Bluetooth permissions.

The manifest now registers:

```xml
<activity
    android:name=".TurnByTurnNavigationActivity"
    android:exported="false"
    android:theme="@style/TurnByTurnNavigationTheme" />
```

### `android/app/src/main/res/values/styles.xml`

Added the temporary NoActionBar theme:

```xml
<style name="TurnByTurnNavigationTheme" parent="@android:style/Theme.Material.Light.NoActionBar">
    <item name="android:windowActionModeOverlay">true</item>
    <item name="android:colorAccent">#176B45</item>
</style>
```

### `android/app/src/main/kotlin/com/example/ddf_app/TurnByTurnNavigationActivity.kt`

Currently a minimal placeholder only so the manifest registration is valid:

```kotlin
class TurnByTurnNavigationActivity : Activity()
```

It is not a working navigation screen yet. The later Step 3 must replace it
with the custom MapLibre `NavigationView` and `NavigationListener` flow.

### `android/app/src/main/kotlin/com/example/ddf_app/navigation/ValhallaRouteClient.kt`

Added:

- `ValhallaRouteErrorCode`
  - `NETWORK`
  - `SERVER`
  - `PARSE`
  - `NO_ROUTE`
  - `PERMISSION`
  - `CANCELLED`
- `ValhallaRouteException`
- `ValhallaRouteRequest`
- `ParsedValhallaRoute`
- `ValhallaRouteParser`
- `ValhallaRouteClient`

The Kotlin request body is:

```json
{
  "locations": [
    {"lat": originLat, "lon": originLon},
    {"lat": destinationLat, "lon": destinationLon}
  ],
  "costing": "truck",
  "format": "osrm",
  "banner_instructions": true,
  "voice_instructions": true,
  "directions_options": {
    "units": "kilometers",
    "language": "en-GB"
  }
}
```

The client posts to `{baseUrl}/route`, uses 8-second connect/read timeouts,
and has an in-memory cache with a default 60-second TTL. The cache key includes
origin, destination, and profile.

The parser:

1. Parses the response using kotlinx serialization JSON.
2. Requires a non-empty `routes` array.
3. Iterates every route, leg, and step.
4. Requires exact camelCase `bannerInstructions` and `voiceInstructions` keys
   on every step.
5. Calls `DirectionsResponse.fromJson(responseBody)`.
6. Adds MapLibre `RouteOptions` with truck profile, `en-GB`, voice/banner flags,
   origin/destination `Position`s, and a generated request UUID.

The client maps non-2xx responses to `SERVER`, connection failures to
`NETWORK`, malformed responses to `PARSE`, and empty routes to `NO_ROUTE`.

### `android/app/src/test/kotlin/com/example/ddf_app/navigation/ValhallaRouteClientTest.kt`

Added three tests:

1. `fixtureParsesCamelCaseInstructionsAndAddsRouteOptions`
   - Loads `/route_sample.json` from `test/fixtures`.
   - Parses it through `ValhallaRouteParser`.
   - Verifies a route is parsed and truck route options are added.

2. `requestContainsTruckFormatLanguageAndInstructionFlags`
   - Verifies `costing = truck`.
   - Verifies `format = osrm`.
   - Verifies `banner_instructions = true`.
   - Verifies `voice_instructions = true`.
   - Verifies `directions_options.language = en-GB`.

3. `parserFailsWhenBannerOrVoiceInstructionsAreMissing`
   - Runs once with `voiceInstructions` removed.
   - Runs once with `bannerInstructions` removed.
   - Expects `ValhallaRouteErrorCode.PARSE` in both cases.

### `lib/route_service.dart`

Changed the Flutter preview route request from OSRM GET to Valhalla POST.

The routing URL comes from:

```dart
const String.fromEnvironment(
  'WASTE_KMC_ROUTING_BASE_URL',
  defaultValue: 'https://valhalla1.openstreetmap.de',
)
```

The code trims a trailing slash and appends `/route`.

The Dart request includes the same fields as Kotlin:

```dart
'costing': 'truck',
'format': 'osrm',
'banner_instructions': true,
'voice_instructions': true,
'directions_options': {
  'units': 'kilometers',
  'language': 'en-GB',
},
```

Existing straight-line fallback behavior is preserved.

Important later follow-up: the real fixture’s route-level `geometry` is an
encoded geometry string rather than a coordinate array. The current Dart
service handles coordinate-array geometry but does not yet decode encoded
polyline geometry, so it will fall back to a straight line for that response.
Add an encoded-polyline decoder during the later Flutter route-preview step.

## Tests run

The first Gradle test run exposed and fixed these issues:

1. MapLibre required compileSdk 37.
2. The coordinate package was `org.maplibre.spatialk.geojson.Position`.
3. JUnit was missing from the Android test configuration.
4. Android `org.json` methods are not mocked in JVM unit tests, so the parser
   and tests were changed to use `kotlinx.serialization.json`.

The focused parser test command passed before the final explicit two-field test
adjustment:

```powershell
cd android
.\gradlew.bat :app:testDebugUnitTest `
  --tests com.example.ddf_app.navigation.ValhallaRouteClientTest `
  --no-daemon
```

It ended with:

```text
BUILD SUCCESSFUL
```

After changing the missing-instruction test to cover both fields separately,
the same command was launched again with `--console=plain`. The latest command
was still running when the previous agent handed off. Poll the active command
session/cell and confirm the final result before doing anything else.

## Current status caveat

The last status check showed:

```text
 M android/app/build.gradle.kts
 M android/app/src/main/AndroidManifest.xml
 M android/app/src/main/res/values/styles.xml
 M lib/route_service.dart
?? android/app/src/main/kotlin/com/example/ddf_app/TurnByTurnNavigationActivity.kt
?? android/app/src/main/kotlin/com/example/ddf_app/navigation/
?? android/app/src/test/
?? route_request.json
?? route_sample.json
?? test/fixtures/
```

Do not delete or edit `test/fixtures/route_sample.json`.

The root `route_request.json` and root `route_sample.json` were already
untracked and were not created or modified by this work. Treat them as user
files unless a later inspection proves otherwise.

## Completed continuation work

The following continuation work is now complete:

- `MainActivity` MethodChannel `wastekmc/navigation`
- `startTurnByTurnNavigation`
- custom native route-fetch Activity using `NavigationView`
- `NavigationListener` result callbacks
- voice guidance through MapLibre navigation options
- off-route detection through default MapLibre navigation options
- `GoogleLocationEngine`
- structured success/cancel/error Activity results
- `lib/native_navigation_service.dart`
- Stops list and selected-stop “Start Turn-by-Turn” buttons
- Flutter MethodChannel tests for success, cancel, error, and timeout
- Flutter Valhalla route-preview test using the saved fixture
- encoded geometry decoding in `lib/route_service.dart`

The Android release-unit task name `:app:testReleaseUnitTest` is not generated
by this Flutter project. The available `:app:testDebugUnitTest` task passes.
No APK build was run.

Latest verification:

- `flutter test`: 39 tests passed.
- `flutter analyze`: no errors; only existing/info-level lints and the new
  deprecated Flutter test helper warning.
- `android\.\gradlew.bat :app:testDebugUnitTest --no-daemon`: passed.
- `android\.\gradlew.bat :app:compileDebugKotlin --no-daemon`: passed.
- `:app:testReleaseUnitTest`: unavailable in this Flutter project, so it was
  not a valid task.
