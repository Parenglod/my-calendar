import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class CalendarDatabase {
  CalendarDatabase._(this._db);
  final Database _db;

  static Future<CalendarDatabase> open() async {
    final directory = await getDatabasesPath();
    await Directory(directory).create(recursive: true);
    final db = await openDatabase(
      p.join(directory, 'offline_calendar.db'),
      version: 2,
      onConfigure: (db) async {
        // Give the foreground and WorkManager isolate time to finish a write.
        await db.execute('PRAGMA busy_timeout=10000');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: _ensureSchema,
    );
    return CalendarDatabase._(db);
  }

  static Future<void> _onCreate(Database db, int _version) => _ensureSchema(db);

  static Future<void> _onUpgrade(
    Database db,
    int _oldVersion,
    int _newVersion,
  ) =>
      _ensureSchema(db);

  static Future<void> _ensureSchema(DatabaseExecutor db) async {
    await db.execute('''
          CREATE TABLE IF NOT EXISTS entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL CHECK(length(title) BETWEEN 1 AND 160),
            day TEXT NOT NULL,
            category TEXT NOT NULL,
            time_type TEXT NOT NULL,
            start_minute INTEGER,
            end_minute INTEGER,
            important INTEGER NOT NULL DEFAULT 0,
            completed INTEGER NOT NULL DEFAULT 0
          )
          ''');
    await db.execute('CREATE INDEX IF NOT EXISTS entries_day ON entries(day)');
    await db.execute('''
          CREATE TABLE IF NOT EXISTS settings (
            id INTEGER PRIMARY KEY CHECK(id = 1),
            morning_enabled INTEGER NOT NULL,
            morning_minute INTEGER NOT NULL,
            evening_enabled INTEGER NOT NULL,
            evening_minute INTEGER NOT NULL,
            show_empty INTEGER NOT NULL,
            permission_prompted INTEGER NOT NULL
          )
          ''');
    await db.insert(
      'settings',
      const AppSettings().toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.execute('''
          CREATE TABLE IF NOT EXISTS scheduler_lease (
            id INTEGER PRIMARY KEY CHECK(id = 1),
            owner TEXT NOT NULL,
            expires INTEGER NOT NULL
          )
          ''');
  }

  Future<List<CalendarEntry>> entries() async {
    final rows = await _db.query(
      'entries',
      orderBy: 'day, start_minute IS NOT NULL, start_minute, id',
    );
    return rows.map(CalendarEntry.fromMap).toList();
  }

  Future<void> saveEntry(CalendarEntry entry) async {
    entry.validate();
    if (entry.id == null) {
      await _db.insert('entries', entry.toMap());
    } else {
      await _db.update(
        'entries',
        entry.toMap(),
        where: 'id = ?',
        whereArgs: [entry.id],
      );
    }
  }

  Future<void> deleteEntry(int id) async {
    await _db.delete('entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<AppSettings> settings() async => AppSettings.fromMap(
    (await _db.query('settings', where: 'id = 1')).single,
  );

  Future<void> saveSettings(AppSettings value) async {
    await _db.update('settings', value.toMap(), where: 'id = 1');
  }

  Future<bool> acquireScheduler(String owner) => _db.transaction((txn) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await txn.query('scheduler_lease', where: 'id = 1');
    if (rows.isNotEmpty && (rows.single['expires'] as int) > now) {
      return false;
    }
    await txn.insert('scheduler_lease', {
      'id': 1,
      'owner': owner,
      'expires': now + 300000,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  });

  Future<void> releaseScheduler(String owner) async {
    await _db.delete('scheduler_lease', where: 'owner = ?', whereArgs: [owner]);
  }

  Future<void> close() => _db.close();
}
