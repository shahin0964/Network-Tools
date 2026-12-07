import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  return DatabaseHelper.instance;
});

/// SQLite storage for diagnostic run history, monitor events, and VPN monitoring sessions.
class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static const _dbName = 'network_tools.db';
  static const _dbVersion = 3;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await _createV1Tables(db);
        await _createV2Tables(db);
        await _createV3Tables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await _createV3Tables(db);
        }
      },
    );
    return _db!;
  }

  Future<void> _createV1Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS diagnostic_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tool_type TEXT NOT NULL,
        target TEXT NOT NULL,
        summary TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_history_created ON diagnostic_history(created_at DESC)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS monitor_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_type TEXT NOT NULL,
        network_type TEXT NOT NULL,
        details TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_monitor_created ON monitor_events(created_at DESC)',
    );
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS vpn_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        mode TEXT NOT NULL,
        target_package TEXT,
        target_label TEXT,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        total_tx_bytes INTEGER NOT NULL DEFAULT 0,
        total_rx_bytes INTEGER NOT NULL DEFAULT 0,
        unique_ips INTEGER NOT NULL DEFAULT 0,
        flows_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_vpn_sessions_started ON vpn_sessions(started_at DESC)',
    );
  }

  Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS lan_networks (
        cidr TEXT PRIMARY KEY,
        ssid TEXT,
        gateway TEXT,
        hosts_found INTEGER NOT NULL DEFAULT 0,
        last_scanned_at INTEGER NOT NULL
      )
    ''');
  }

  Future<void> clearAllHistory() async {
    final db = await database;
    await db.delete('diagnostic_history');
    await db.delete('monitor_events');
    await db.delete('vpn_sessions');
    await db.delete('lan_networks');
  }
}
