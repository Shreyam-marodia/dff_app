import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';
import 'reading_payload.dart';

class QueuedReading {
  const QueuedReading({
    required this.id,
    required this.payload,
    required this.createdAt,
  });

  final int id;
  final ReadingPayload payload;
  final DateTime createdAt;
}

abstract interface class ReadingStore {
  Future<int> enqueue(ReadingPayload payload);

  Future<List<QueuedReading>> pending();

  Future<void> acknowledge(int id);
}

class ReadingQueue {
  const ReadingQueue(this.store);

  final ReadingStore store;

  Future<int> enqueue(ReadingPayload payload) => store.enqueue(payload);

  Future<List<QueuedReading>> pending() => store.pending();

  Future<void> acknowledge(int id) => store.acknowledge(id);
}

class DatabaseReadingStore implements ReadingStore {
  @override
  Future<int> enqueue(ReadingPayload payload) async {
    final database = await DatabaseHelper.instance.database;
    final id = await database.insert('queued_readings', {
      'device_id': payload.deviceId,
      'ts': payload.ts,
      'payload_json': payload.toPayloadJson(),
      'created_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id >= 0) return id;

    final rows = await database.query(
      'queued_readings',
      columns: ['id'],
      where: 'device_id = ? AND ts = ?',
      whereArgs: [payload.deviceId, payload.ts],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Queued reading was ignored but could not be found');
    }
    return rows.single['id'] as int;
  }

  @override
  Future<List<QueuedReading>> pending() async {
    final database = await DatabaseHelper.instance.database;
    final rows = await database.query('queued_readings', orderBy: 'id ASC');
    return rows
        .map(
          (row) => QueuedReading(
            id: row['id'] as int,
            payload: ReadingPayload.fromPayloadJson(
              row['payload_json'] as String,
            ),
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              row['created_at'] as int,
            ),
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> acknowledge(int id) async {
    final database = await DatabaseHelper.instance.database;
    await database.delete('queued_readings', where: 'id = ?', whereArgs: [id]);
  }
}
