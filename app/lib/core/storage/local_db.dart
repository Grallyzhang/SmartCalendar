import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:smart_calendar/core/models/models.dart';

/// 本地 SQLite 只读镜像缓存（Windows 使用 ffi，Android 使用原生 sqflite）。
class LocalDb {
  Database? _db;

  Future<void> init() async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dir = await getApplicationSupportDirectory();
    final path = p.join(dir.path, 'smart_calendar.db');
    _db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE cached_events (
              id TEXT PRIMARY KEY,
              userId TEXT NOT NULL,
              startAt INTEGER NOT NULL,
              endAt INTEGER NOT NULL,
              isAllDay INTEGER NOT NULL,
              payload TEXT NOT NULL,
              updatedAt TEXT NOT NULL
            )
          ''');
          await db.execute(
              'CREATE INDEX idx_events_range ON cached_events(userId, startAt, endAt)');
          await db.execute('''
            CREATE TABLE cached_tasks (
              id TEXT PRIMARY KEY,
              userId TEXT NOT NULL,
              parentId TEXT,
              status TEXT NOT NULL,
              payload TEXT NOT NULL,
              updatedAt TEXT NOT NULL
            )
          ''');
          await db.execute('CREATE INDEX idx_tasks_user ON cached_tasks(userId)');
          await db.execute('''
            CREATE TABLE sync_meta (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        },
      ),
    );
  }

  Database get db {
    final database = _db;
    if (database == null) throw StateError('LocalDb 尚未初始化');
    return database;
  }

  // ---------- 查询 ----------

  Future<List<CalendarEvent>> eventsInRange(
      String userId, DateTime rangeStart, DateTime rangeEnd) async {
    // startAt < rangeEnd && endAt > rangeStart
    final rows = await db.query(
      'cached_events',
      where: 'userId = ? AND startAt < ? AND endAt > ?',
      whereArgs: [userId, rangeEnd.millisecondsSinceEpoch, rangeStart.millisecondsSinceEpoch],
      orderBy: 'startAt ASC',
    );
    return rows
        .map((r) => CalendarEvent.fromJson(jsonDecode(r['payload'] as String)))
        .where((e) => !e.isDeleted)
        .toList();
  }

  Future<List<TaskItem>> allTasks(String userId) async {
    final rows = await db.query('cached_tasks', where: 'userId = ?', whereArgs: [userId]);
    return rows
        .map((r) => TaskItem.fromJson(jsonDecode(r['payload'] as String)))
        .where((t) => !t.isDeleted)
        .toList();
  }

  // ---------- 写入（同步/服务端成功后） ----------

  Future<void> upsertEvents(String userId, List<CalendarEvent> events) async {
    await db.transaction((txn) async {
      for (final e in events) {
        if (e.isDeleted) {
          await txn.delete('cached_events', where: 'id = ?', whereArgs: [e.id]);
          continue;
        }
        await txn.insert(
          'cached_events',
          {
            'id': e.id,
            'userId': userId,
            'startAt': e.startAt.millisecondsSinceEpoch,
            'endAt': e.endAt.millisecondsSinceEpoch,
            'isAllDay': e.isAllDay ? 1 : 0,
            'payload': jsonEncode(e.toJson()),
            'updatedAt': e.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertTasks(String userId, List<TaskItem> tasks) async {
    await db.transaction((txn) async {
      for (final t in tasks) {
        if (t.isDeleted) {
          await txn.delete('cached_tasks', where: 'id = ?', whereArgs: [t.id]);
          continue;
        }
        await txn.insert(
          'cached_tasks',
          {
            'id': t.id,
            'userId': userId,
            'parentId': t.parentId,
            'status': t.status,
            'payload': jsonEncode(t.toJson()),
            'updatedAt': t.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  // ---------- 同步游标 ----------

  Future<String?> getMeta(String key) async {
    final rows = await db.query('sync_meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert('sync_meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearUser(String userId) async {
    await db.transaction((txn) async {
      await txn.delete('cached_events', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('cached_tasks', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('sync_meta', where: 'key LIKE ?', whereArgs: ['%$userId']);
    });
  }
}
