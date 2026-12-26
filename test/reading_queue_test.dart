import 'package:ddf_app/reading_payload.dart';
import 'package:ddf_app/reading_queue.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryReadingStore implements ReadingStore {
  final Map<int, QueuedReading> _rows = {};
  int _nextId = 1;

  @override
  Future<void> acknowledge(int id) async {
    _rows.remove(id);
  }

  @override
  Future<void> markRejected(int id, String reason) async {
    final row = _rows[id];
    if (row == null) return;
    _rows[id] = QueuedReading(
      id: row.id,
      payload: row.payload,
      createdAt: row.createdAt,
      status: 'rejected',
      rejectReason: reason,
    );
  }

  @override
  Future<int> enqueue(ReadingPayload payload) async {
    for (final row in _rows.values) {
      if (row.payload.deviceId == payload.deviceId &&
          row.payload.ts == payload.ts) {
        return row.id;
      }
    }
    final id = _nextId++;
    _rows[id] = QueuedReading(
      id: id,
      payload: payload,
      createdAt: DateTime(2026),
      status: 'pending',
    );
    return id;
  }

  @override
  Future<List<QueuedReading>> pending() async => _rows.values
      .where((row) => row.status == 'pending')
      .toList(growable: false);

  @override
  Future<List<QueuedReading>> rejected() async => _rows.values
      .where((row) => row.status == 'rejected')
      .toList(growable: false);
}

void main() {
  final payload = ReadingPayload(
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

  test('reading payload round-trips the exact HTTPS fields', () {
    expect(
      ReadingPayload.fromPayloadJson(payload.toPayloadJson()).toJson(),
      payload.toJson(),
    );
  });

  test('queue keeps a reading until broker acknowledgement', () async {
    final queue = ReadingQueue(MemoryReadingStore());
    final id = await queue.enqueue(payload);
    expect(await queue.pending(), hasLength(1));
    await queue.acknowledge(id);
    expect(await queue.pending(), isEmpty);
  });

  test('queue deduplicates device_id and ts', () async {
    final queue = ReadingQueue(MemoryReadingStore());
    final first = await queue.enqueue(payload);
    final duplicate = await queue.enqueue(payload);
    expect(duplicate, first);
    expect(await queue.pending(), hasLength(1));
  });

  test('validation rejection stays queued and is not retried', () async {
    final queue = ReadingQueue(MemoryReadingStore());
    final id = await queue.enqueue(payload);
    await queue.markRejected(id, 'Invalid stop');
    expect(await queue.pending(), isEmpty);
    expect(await queue.rejected(), hasLength(1));
    expect((await queue.rejected()).single.rejectReason, 'Invalid stop');
  });
}
