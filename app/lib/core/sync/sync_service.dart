import 'dart:convert';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/storage/local_db.dart';

/// 增量同步：keyset 游标 (updatedAt, id)，每页成功写入后才推进游标。
class SyncService {
  final ApiClient api;
  final LocalDb db;

  SyncService(this.api, this.db);

  Future<void> syncAll(String userId) async {
    await _syncEvents(userId);
    await _syncLists(userId);
    await _syncTags(userId);
    await _syncTasks(userId);
    await syncTaskTags(userId);
    await _syncReviews(userId);
  }

  Future<void> _syncEvents(String userId) => _syncEntity<CalendarEvent>(
        userId: userId,
        path: '/sync/events',
        cursorName: 'events',
        fromJson: CalendarEvent.fromJson,
        upsert: db.upsertEvents,
      );

  Future<void> _syncLists(String userId) => _syncEntity<TaskList>(
        userId: userId,
        path: '/sync/lists',
        cursorName: 'lists',
        fromJson: TaskList.fromJson,
        upsert: db.upsertLists,
      );

  Future<void> _syncTags(String userId) => _syncEntity<Tag>(
        userId: userId,
        path: '/sync/tags',
        cursorName: 'tags',
        fromJson: Tag.fromJson,
        upsert: db.upsertTags,
      );

  Future<void> _syncTasks(String userId) => _syncEntity<TaskItem>(
        userId: userId,
        path: '/sync/tasks',
        cursorName: 'tasks',
        fromJson: TaskItem.fromJson,
        upsert: db.upsertTasks,
      );

  Future<void> syncTaskTags(String userId) => _syncEntity<TaskTag>(
        userId: userId,
        path: '/sync/task-tags',
        cursorName: 'task_tags',
        fromJson: TaskTag.fromJson,
        upsert: db.upsertTaskTags,
      );

  Future<void> _syncReviews(String userId) => _syncEntity<DailyReview>(
        userId: userId,
        path: '/sync/reviews',
        cursorName: 'reviews',
        fromJson: DailyReview.fromJson,
        upsert: db.upsertReviews,
      );

  Future<void> _syncEntity<T>({
    required String userId,
    required String path,
    required String cursorName,
    required T Function(Map<String, dynamic> json) fromJson,
    required Future<void> Function(String userId, List<T> items) upsert,
  }) async {
    final metaKey = '${cursorName}_cursor_$userId';
    String? cursorUpdatedAt;
    String? cursorId;
    final saved = await db.getMeta(metaKey);
    if (saved != null) {
      final cursor = jsonDecode(saved) as Map<String, dynamic>;
      cursorUpdatedAt = cursor['updatedAt'] as String?;
      cursorId = cursor['id'] as String?;
    }

    while (true) {
      final response = await api.dio.get(path, queryParameters: {
        if (cursorUpdatedAt != null) 'cursorUpdatedAt': cursorUpdatedAt,
        if (cursorId != null) 'cursorId': cursorId,
        'limit': 200,
      });
      final data = response.data as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>)
          .map((item) => fromJson(
              Map<String, dynamic>.from(item as Map<dynamic, dynamic>)))
          .toList();
      await upsert(userId, items);
      final rawCursor = data['nextCursor'];
      final cursor = rawCursor == null
          ? null
          : Map<String, dynamic>.from(rawCursor as Map<dynamic, dynamic>);
      if (cursor != null) {
        cursorUpdatedAt = cursor['updatedAt'] as String;
        cursorId = cursor['id'] as String;
        await db.setMeta(metaKey, jsonEncode(cursor));
      }
      if (data['hasMore'] != true) break;
    }
  }
}
