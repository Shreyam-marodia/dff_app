import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

class BlePersistedState {
  const BlePersistedState({
    required this.mixAlertActive,
    required this.sortDoneCounter,
  });

  final bool mixAlertActive;
  final int sortDoneCounter;
}

bool didSortDoneChange(int? previous, int current) =>
    previous != null && previous != current;

bool shouldShowInitialMixAlert({
  required bool mixed,
  required bool sortChangedSincePersisted,
}) => mixed && !sortChangedSincePersisted;

abstract interface class BleStateStore {
  Future<BlePersistedState?> load();

  Future<void> save(BlePersistedState state);
}

class DatabaseBleStateStore implements BleStateStore {
  @override
  Future<BlePersistedState?> load() async {
    final database = await DatabaseHelper.instance.database;
    final rows = await database.query(
      'ble_state',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return BlePersistedState(
      mixAlertActive: rows.single['mix_alert_active'] == 1,
      sortDoneCounter: rows.single['sort_done_counter'] as int,
    );
  }

  @override
  Future<void> save(BlePersistedState state) async {
    final database = await DatabaseHelper.instance.database;
    await database.insert('ble_state', {
      'id': 1,
      'mix_alert_active': state.mixAlertActive ? 1 : 0,
      'sort_done_counter': state.sortDoneCounter,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
