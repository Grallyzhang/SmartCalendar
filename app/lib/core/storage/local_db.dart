import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:smart_calendar/core/models/models.dart';

/// 本地 SQLite 只读镜像缓存（Windows 使用 ffi，Android 使用原生 sqflite）。
class LocalDb {
  Database? _db;

  Future<void> init({String? path}) async {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final databasePath = path ??
        p.join(
            (await getApplicationSupportDirectory()).path, 'smart_calendar.db');
    _db = await databaseFactory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) async {
          await _createV1Tables(db);
          await _createV2Tables(db);
          await _createV3Tables(db);
          await _createV4Tables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createV2Tables(db);
          if (oldVersion < 3) await _createV3Tables(db);
          if (oldVersion < 4) await _createV4Tables(db);
        },
      ),
    );
  }

  Database get db {
    final database = _db;
    if (database == null) throw StateError('LocalDb 尚未初始化');
    return database;
  }

  Future<void> _createV1Tables(DatabaseExecutor db) async {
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
  }

  Future<void> _createV2Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE cached_lists (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        archivedAt TEXT,
        sortOrder INTEGER NOT NULL,
        payload TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_lists_user ON cached_lists(userId)');
    await db.execute('''
      CREATE TABLE cached_tags (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        payload TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_tags_user ON cached_tags(userId)');
    await db.execute('''
      CREATE TABLE cached_task_tags (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        taskId TEXT NOT NULL,
        tagId TEXT NOT NULL,
        payload TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_task_tags_task ON cached_task_tags(userId, taskId)');
  }

  Future<void> _createV3Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE cached_reviews (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        localDate TEXT NOT NULL,
        payload TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_reviews_user ON cached_reviews(userId, localDate)');
  }

  Future<void> _createV4Tables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE today_logs (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        occurredAt INTEGER NOT NULL,
        payload TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_today_logs_day ON today_logs(userId, occurredAt)');
  }

  // ---------- 查询 ----------

  Future<List<CalendarEvent>> eventsInRange(
      String userId, DateTime rangeStart, DateTime rangeEnd) async {
    // startAt < rangeEnd && endAt > rangeStart
    final rows = await db.query(
      'cached_events',
      where: 'userId = ? AND startAt < ?',
      whereArgs: [userId, rangeEnd.millisecondsSinceEpoch],
      orderBy: 'startAt ASC',
    );
    return rows
        .map((r) => CalendarEvent.fromJson(jsonDecode(r['payload'] as String)))
        .where((e) =>
            !e.isDeleted &&
            e.startAt.isBefore(rangeEnd) &&
            (e.recurrenceRule != null || e.endAt.isAfter(rangeStart)))
        .toList();
  }

  Future<List<CalendarEvent>> allEvents(String userId) async {
    final rows = await db.query('cached_events',
        where: 'userId = ?', whereArgs: [userId], orderBy: 'startAt ASC');
    return rows
        .map((r) => CalendarEvent.fromJson(jsonDecode(r['payload'] as String)))
        .where((event) => !event.isDeleted)
        .toList();
  }

  Future<List<TaskItem>> allTasks(String userId) async {
    final rows = await db
        .query('cached_tasks', where: 'userId = ?', whereArgs: [userId]);
    final links = await allTaskTags(userId);
    final tagIdsByTask = <String, Set<String>>{};
    for (final link in links) {
      tagIdsByTask.putIfAbsent(link.taskId, () => <String>{}).add(link.tagId);
    }
    return rows
        .map((r) => TaskItem.fromJson(jsonDecode(r['payload'] as String)))
        .where((t) => !t.isDeleted && !t.isCancelled)
        .map((t) => t.withTagIds(
            (tagIdsByTask[t.id] ?? const <String>{}).toList(growable: false)))
        .toList();
  }

  Future<List<TaskList>> allLists(String userId) async {
    final rows = await db.query(
      'cached_lists',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'sortOrder ASC, archivedAt IS NOT NULL ASC, rowid ASC',
    );
    return rows
        .map((r) => TaskList.fromJson(jsonDecode(r['payload'] as String)))
        .where((list) => !list.isDeleted)
        .toList();
  }

  Future<List<Tag>> allTags(String userId) async {
    final rows = await db.query(
      'cached_tags',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'rowid ASC',
    );
    return rows
        .map((r) => Tag.fromJson(jsonDecode(r['payload'] as String)))
        .where((tag) => !tag.isDeleted)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<List<TaskTag>> allTaskTags(String userId) async {
    final rows = await db.query(
      'cached_task_tags',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'taskId ASC, updatedAt ASC, id ASC',
    );
    return rows
        .map((r) => TaskTag.fromJson(jsonDecode(r['payload'] as String)))
        .where((link) => !link.isDeleted)
        .toList();
  }

  Future<List<DailyReview>> allReviews(String userId) async {
    final rows = await db.query('cached_reviews',
        where: 'userId = ?', whereArgs: [userId], orderBy: 'localDate DESC');
    return rows
        .map((r) => DailyReview.fromJson(jsonDecode(r['payload'] as String)))
        .where((review) => review.deletedAt == null)
        .toList();
  }

  Future<List<TodayLogEntry>> todayLogs(String userId, DateTime day) async {
    final localDay = day.toLocal();
    final start = DateTime(localDay.year, localDay.month, localDay.day);
    final end = start.add(const Duration(days: 1));
    final rows = await db.query(
      'today_logs',
      where: 'userId = ? AND occurredAt >= ? AND occurredAt < ?',
      whereArgs: [
        userId,
        start.toUtc().millisecondsSinceEpoch,
        end.toUtc().millisecondsSinceEpoch,
      ],
      orderBy: 'occurredAt DESC',
    );
    return rows
        .map((row) =>
            TodayLogEntry.fromJson(jsonDecode(row['payload'] as String)))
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

  Future<void> upsertLists(String userId, List<TaskList> lists) async {
    await db.transaction((txn) async {
      for (final list in lists) {
        if (list.isDeleted) {
          await txn
              .delete('cached_lists', where: 'id = ?', whereArgs: [list.id]);
          continue;
        }
        await txn.insert(
          'cached_lists',
          {
            'id': list.id,
            'userId': userId,
            'archivedAt': list.archivedAt?.toIso8601String(),
            'sortOrder': list.sortOrder,
            'payload': jsonEncode(list.toJson()),
            'updatedAt': list.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertTags(String userId, List<Tag> tags) async {
    await db.transaction((txn) async {
      for (final tag in tags) {
        if (tag.isDeleted) {
          await txn.delete('cached_tags', where: 'id = ?', whereArgs: [tag.id]);
          continue;
        }
        await txn.insert(
          'cached_tags',
          {
            'id': tag.id,
            'userId': userId,
            'payload': jsonEncode(tag.toJson()),
            'updatedAt': tag.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertTaskTags(String userId, List<TaskTag> links) async {
    await db.transaction((txn) async {
      for (final link in links) {
        if (link.isDeleted) {
          await txn.delete('cached_task_tags',
              where: 'id = ?', whereArgs: [link.id]);
          continue;
        }
        await txn.insert(
          'cached_task_tags',
          {
            'id': link.id,
            'userId': userId,
            'taskId': link.taskId,
            'tagId': link.tagId,
            'payload': jsonEncode(link.toJson()),
            'updatedAt': link.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertReviews(String userId, List<DailyReview> reviews) async {
    await db.transaction((txn) async {
      for (final review in reviews) {
        if (review.deletedAt != null) {
          await txn.delete('cached_reviews',
              where: 'id = ?', whereArgs: [review.id]);
          continue;
        }
        await txn.insert(
          'cached_reviews',
          {
            'id': review.id,
            'userId': userId,
            'localDate': review.localDate.toIso8601String(),
            'payload': jsonEncode(review.toJson()),
            'updatedAt': review.updatedAt.toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertTodayLog(String userId, TodayLogEntry entry) async {
    await db.insert(
      'today_logs',
      {
        'id': entry.id,
        'userId': userId,
        'occurredAt': entry.occurredAt.toUtc().millisecondsSinceEpoch,
        'payload': jsonEncode(entry.toJson()),
        'updatedAt': entry.updatedAt.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteTodayLog(String userId, String id) async {
    await db.delete('today_logs',
        where: 'userId = ? AND id = ?', whereArgs: [userId, id]);
  }

  // ---------- 同步游标 ----------

  Future<String?> getMeta(String key) async {
    final rows =
        await db.query('sync_meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert('sync_meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearUser(String userId) async {
    await db.transaction((txn) async {
      await txn
          .delete('cached_events', where: 'userId = ?', whereArgs: [userId]);
      await txn
          .delete('cached_tasks', where: 'userId = ?', whereArgs: [userId]);
      await txn
          .delete('cached_lists', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('cached_tags', where: 'userId = ?', whereArgs: [userId]);
      await txn
          .delete('cached_task_tags', where: 'userId = ?', whereArgs: [userId]);
      await txn
          .delete('cached_reviews', where: 'userId = ?', whereArgs: [userId]);
      await txn.delete('today_logs', where: 'userId = ?', whereArgs: [userId]);
      await txn
          .delete('sync_meta', where: 'key LIKE ?', whereArgs: ['%$userId']);
    });
  }
}
