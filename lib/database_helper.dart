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

    return await openDatabase(path, version: 1, onCreate: _createDB);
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
  }

  // Used by the BLE Listener
  Future<int> insertLog(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert('load_cell_logs', row);
  }

  // Used by the Sync Engine
  Future<List<Map<String, dynamic>>> getUnsyncedLogs() async {
    final db = await instance.database;
    return await db.query('load_cell_logs', where: 'is_synced = ?', whereArgs: [0]);
  }

  // Used after successful Render API POST
  Future<void> markAsSynced(int id) async {
    final db = await instance.database;
    await db.update('load_cell_logs', {'is_synced': 1}, where: 'id = ?', whereArgs: [id]);
  }

  // Used by the UI to show recent history (newest first)
  Future<List<Map<String, dynamic>>> getAllLogs({int limit = 100}) async {
    final db = await instance.database;
    return await db.query('load_cell_logs', orderBy: 'id DESC', limit: limit);
  }
}
