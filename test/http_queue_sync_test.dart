import 'package:ddf_app/api_client.dart';
import 'package:ddf_app/auth_session.dart';
import 'package:ddf_app/auth_store.dart';
import 'package:ddf_app/http_queue_sync.dart';
import 'package:ddf_app/reading_payload.dart';
import 'package:ddf_app/reading_queue.dart';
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

class MemoryReadingStore implements ReadingStore {
  final Map<int, QueuedReading> rows = {};
  int nextId = 1;

  @override
  Future<void> acknowledge(int id) async {
    rows.remove(id);
  }

  @override
  Future<void> acknowledgeByDeviceAndTs(String deviceId, int ts) async {
    rows.removeWhere(
      (_, row) => row.payload.deviceId == deviceId && row.payload.ts == ts,
    );
  }

  @override
  Future<int> enqueue(ReadingPayload payload) async {
    final id = nextId++;
    rows[id] = QueuedReading(
      id: id,
      payload: payload,
      createdAt: DateTime(2026),
      status: 'pending',
    );
    return id;
  }

  @override
  Future<void> markRejected(int id, String reason) async {
    final row = rows[id];
    if (row == null) return;
    rows[id] = QueuedReading(
      id: row.id,
      payload: row.payload,
      createdAt: row.createdAt,
      status: 'rejected',
      rejectReason: reason,
    );
  }

  @override
  Future<List<QueuedReading>> pending() async => rows.values
      .where((row) => row.status == 'pending')
      .toList(growable: false);

  @override
  Future<List<QueuedReading>> rejected() async => rows.values
      .where((row) => row.status == 'rejected')
      .toList(growable: false);
}

class FakeApiClient extends ApiClient {
  FakeApiClient() : super(baseUrl: 'https://example.com');

  int postAttempts = 0;
  int refreshAttempts = 0;
  Object? postError;
  final List<Object?> postErrors = [];

  @override
  Future<void> postReading(AuthSession session, ReadingPayload payload) async {
    postAttempts++;
    final error = postErrors.isNotEmpty ? postErrors.removeAt(0) : postError;
    if (error != null) throw error;
  }

  @override
  Future<AuthSession> refresh(String refreshToken) async {
    refreshAttempts++;
    return AuthSession(
      accessToken: 'new-access',
      refreshToken: 'new-refresh',
      expiresAt: 4102444800,
    );
  }
}

ReadingPayload payload() {
  return ReadingPayload(
    deviceId: '1CDBD443ED20',
    ts: 1760000000,
    lat: 12.34,
    lon: 56.78,
    dryWeightKg: 182.336,
    dryStatus: 0,
    wetWeightKg: 10.5,
    wetStatus: 0,
    gasRaw: [1, 2, 3],
    mixed: false,
    stopId: 'stop-1',
    gpsAccuracyM: 4.2,
  );
}

AuthSession session() {
  return AuthSession(
    accessToken: 'access',
    refreshToken: 'refresh',
    expiresAt: 4102444800,
  );
}

void main() {
  test('success response deletes queued reading', () async {
    final store = MemoryReadingStore();
    final queue = ReadingQueue(store);
    final authStore = MemoryAuthStore()..session = session();
    final api = FakeApiClient();
    final sync = HttpQueueSync(
      queue: queue,
      apiClient: api,
      authStore: authStore,
    );
    await queue.enqueue(payload());

    await sync.syncPending();

    expect(await queue.pending(), isEmpty);
    expect(api.postAttempts, 1);
    await sync.dispose();
  });

  test('validation error marks row rejected', () async {
    final store = MemoryReadingStore();
    final queue = ReadingQueue(store);
    final authStore = MemoryAuthStore()..session = session();
    final api = FakeApiClient()
      ..postError = const ValidationException('Invalid stop');
    final sync = HttpQueueSync(
      queue: queue,
      apiClient: api,
      authStore: authStore,
    );
    await queue.enqueue(payload());

    await expectLater(sync.syncPending(), throwsA(isA<ValidationException>()));

    expect(await queue.pending(), isEmpty);
    expect(await queue.rejected(), hasLength(1));
    expect(sync.lastError.value, 'Invalid stop');
    await sync.dispose();
  });

  test('401 refreshes token and retries once', () async {
    final store = MemoryReadingStore();
    final queue = ReadingQueue(store);
    final authStore = MemoryAuthStore()..session = session();
    final api = FakeApiClient();
    final sync = HttpQueueSync(
      queue: queue,
      apiClient: api,
      authStore: authStore,
    );
    await queue.enqueue(payload());
    api.postErrors.add(const UnauthorizedException('expired'));

    await sync.syncPending();

    expect(api.refreshAttempts, 1);
    expect(api.postAttempts, 2);
    expect(await queue.pending(), isEmpty);
    await sync.dispose();
  });

  test('network error leaves row pending', () async {
    final store = MemoryReadingStore();
    final queue = ReadingQueue(store);
    final authStore = MemoryAuthStore()..session = session();
    final api = FakeApiClient()..postError = const NetworkException('offline');
    final sync = HttpQueueSync(
      queue: queue,
      apiClient: api,
      authStore: authStore,
    );
    await queue.enqueue(payload());

    await expectLater(sync.syncPending(), throwsA(isA<NetworkException>()));

    expect(await queue.pending(), hasLength(1));
    expect(sync.lastError.value, 'offline');
    await sync.dispose();
  });
}
