import 'package:ddf_app/api_client.dart';
import 'package:ddf_app/auth_session.dart';
import 'package:ddf_app/auth_store.dart';
import 'package:ddf_app/https_stop_sync.dart';
import 'package:ddf_app/stop_list.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryAuthStore implements AuthStore {
  AuthSession? session;

  @override
  Future<void> clear() async {
    session = null;
  }

  @override
  Future<AuthSession?> load() async => session;

  @override
  Future<void> save(AuthSession value) async {
    session = value;
  }
}

class MemoryStopListStore implements StopListStore {
  final Map<String, StopListPayload> rows = {};

  @override
  Future<StopListPayload?> load(String deviceId, String date) async {
    return rows['$deviceId:$date'];
  }

  @override
  Future<void> markDone(String deviceId, String date, String stopId) async {
    final payload = rows['$deviceId:$date'];
    if (payload == null) return;
    rows['$deviceId:$date'] = StopListPayload(
      date: date,
      stops: payload.stops
          .map(
            (stop) => stop.stopId == stopId
                ? StopEntry(
                    stopId: stop.stopId,
                    lat: stop.lat,
                    lon: stop.lon,
                    radiusM: stop.radiusM,
                    status: StopStatus.done,
                  )
                : stop,
          )
          .toList(growable: false),
    );
  }

  @override
  Future<void> save(String deviceId, StopListPayload payload) async {
    rows['$deviceId:${payload.date}'] = payload;
  }
}

class FakeApiClient extends ApiClient {
  FakeApiClient({required this.payload})
    : super(baseUrl: 'https://example.com');

  final StopListPayload payload;

  @override
  Future<StopListPayload> getStops(AuthSession session) async => payload;

  @override
  Future<AuthSession> refresh(String refreshToken) async {
    return AuthSession(
      accessToken: 'new-access',
      refreshToken: 'new-refresh',
      expiresAt: 4102444800,
    );
  }
}

void main() {
  final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
  final payload = StopListPayload(
    date: today,
    stops: [
      const StopEntry(
        stopId: 'stop-1',
        lat: 12.34,
        lon: 56.78,
        radiusM: 50,
        status: StopStatus.pending,
      ),
    ],
  );

  test('stop-list payload round-trips confirmed JSON', () {
    final parsed = StopListPayload.fromPayloadJson(payload.toPayloadJson());
    expect(parsed.date, today);
    expect(parsed.stops.single.stopId, 'stop-1');
    expect(parsed.stops.single.radiusM, 50);
    expect(parsed.stops.single.status, StopStatus.pending);
  });

  test('stop-list parser rejects invalid radius and status', () {
    final invalidRadius = payload.toJson();
    invalidRadius['stops'] = [
      {
        'stop_id': 'stop-1',
        'lat': 0.0,
        'lon': 0.0,
        'radius_m': 0,
        'status': 'pending',
      },
    ];
    expect(
      () => StopListPayload.fromJson(invalidRadius),
      throwsFormatException,
    );

    final invalidStatus = payload.toJson();
    invalidStatus['stops'] = [
      {
        'stop_id': 'stop-1',
        'lat': 0.0,
        'lon': 0.0,
        'radius_m': 50,
        'status': 'unknown',
      },
    ];
    expect(
      () => StopListPayload.fromJson(invalidStatus),
      throwsFormatException,
    );
  });

  test('HTTPS stop sync fetches and stores today’s list', () async {
    final authStore = MemoryAuthStore()
      ..session = AuthSession(
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: 4102444800,
      );
    final store = MemoryStopListStore();
    final sync = HttpsStopSync(
      apiClient: FakeApiClient(payload: payload),
      authStore: authStore,
      store: store,
    );

    await sync.start('1CDBD443ED20');

    expect(sync.latest.value?.date, today);
    expect(store.rows['1CDBD443ED20:$today']?.stops.single.stopId, 'stop-1');
    await sync.dispose();
  });
}
