import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('telemetry.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 5,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE load_cell_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        weight REAL NOT NULL,
        lat REAL NOT NULL,
        lng REAL NOT NULL,
        timestamp TEXT NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _createBleStateTable(db);
    await _createQueuedReadingsTable(db);
    await _createStopListsTable(db);
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createBleStateTable(db);
    }
    if (oldVersion < 3) {
      await _createQueuedReadingsTable(db);
    }
    if (oldVersion < 4) {
      await _createStopListsTable(db);
    }
    if (oldVersion < 5) {
      await db.execute(
        "ALTER TABLE queued_readings "
        "ADD COLUMN status TEXT NOT NULL DEFAULT 'pending'",
      );
      await db.execute(
        'ALTER TABLE queued_readings ADD COLUMN reject_reason TEXT',
      );
    }
  }

  Future<void> _createBleStateTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ble_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        mix_alert_active INTEGER NOT NULL DEFAULT 0,
        sort_done_counter INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createQueuedReadingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS queued_readings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_id TEXT NOT NULL,
        ts INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        reject_reason TEXT,
        UNIQUE(device_id, ts)
      )
    ''');
  }

  Future<void> _createStopListsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stop_lists (
        device_id TEXT NOT NULL,
        date TEXT NOT NULL,
        stop_id TEXT NOT NULL,
        lat REAL NOT NULL,
        lon REAL NOT NULL,
        radius_m REAL NOT NULL,
        status TEXT NOT NULL,
        PRIMARY KEY(device_id, date, stop_id)
      )
    ''');
  }

  // Used by the BLE Listener
  Future<int> insertLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('load_cell_logs', row);
  }

  // Used by the Sync Engine
  Future<List<Map<String, dynamic>>> getUnsyncedLogs() async {
    final db = await instance.database;
    return await db.query(
      'load_cell_logs',
      where: 'is_synced = ?',
      whereArgs: [0],
    );
  }

  // Used after successful Render API POST
  Future<void> markAsSynced(int id) async {
    final db = await instance.database;
    await db.update(
      'load_cell_logs',
      {'is_synced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // Used by the UI to show recent history (newest first)
  Future<List<Map<String, dynamic>>> getAllLogs({int limit = 100}) async {
    final db = await instance.database;
    return await db.query('load_cell_logs', orderBy: 'id DESC', limit: limit);
  }
}
