import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

class CalendarDatabase {
  CalendarDatabase._(this._db);
  final Database _db;

  static Future<CalendarDatabase> open() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'offline_calendar.db'),
      version: 1,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA journal_mode=WAL');
        await db.execute('PRAGMA busy_timeout=10000');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT CHECK(id < 500000000),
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
        await db.execute('CREATE INDEX entries_day ON entries(day)');
        await db.execute('''
          CREATE TABLE settings (
            id INTEGER PRIMARY KEY CHECK(id = 1),
            morning_enabled INTEGER NOT NULL,
            morning_minute INTEGER NOT NULL,
            evening_enabled INTEGER NOT NULL,
            evening_minute INTEGER NOT NULL,
            show_empty INTEGER NOT NULL,
            permission_prompted INTEGER NOT NULL
          )
        ''');
        await db.insert('settings', const AppSettings().toMap());
        await db.execute('''
          CREATE TABLE scheduler_lease (
            id INTEGER PRIMARY KEY CHECK(id = 1),
            owner TEXT NOT NULL,
            expires INTEGER NOT NULL
          )
        ''');
      },
    );
    return CalendarDatabase._(db);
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
