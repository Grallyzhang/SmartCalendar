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
    await _syncTasks(userId);
  }

  Future<void> _syncEvents(String userId) async {
    final metaKey = 'events_cursor_$userId';
    String? cursorUpdatedAt;
    String? cursorId;
    final saved = await db.getMeta(metaKey);
    if (saved != null) {
      final cursor = jsonDecode(saved);
      cursorUpdatedAt = cursor['updatedAt'] as String?;
      cursorId = cursor['id'] as String?;
    }

    while (true) {
      final response = await api.dio.get('/sync/events', queryParameters: {
        if (cursorUpdatedAt != null) 'cursorUpdatedAt': cursorUpdatedAt,
        if (cursorId != null) 'cursorId': cursorId,
        'limit': 200,
      });
      final data = response.data as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>)
          .map((e) => CalendarEvent.fromJson(e as Map<String, dynamic>))
          .toList();
      await db.upsertEvents(userId, items);
      final cursor = data['nextCursor'] as Map<String, dynamic>?;
      if (cursor != null) {
        cursorUpdatedAt = cursor['updatedAt'] as String;
        cursorId = cursor['id'] as String;
        await db.setMeta(metaKey, jsonEncode(cursor));
      }
      if (data['hasMore'] != true) break;
    }
  }

  Future<void> _syncTasks(String userId) async {
    final metaKey = 'tasks_cursor_$userId';
    String? cursorUpdatedAt;
    String? cursorId;
    final saved = await db.getMeta(metaKey);
    if (saved != null) {
      final cursor = jsonDecode(saved);
      cursorUpdatedAt = cursor['updatedAt'] as String?;
      cursorId = cursor['id'] as String?;
    }

    while (true) {
      final response = await api.dio.get('/sync/tasks', queryParameters: {
        if (cursorUpdatedAt != null) 'cursorUpdatedAt': cursorUpdatedAt,
        if (cursorId != null) 'cursorId': cursorId,
        'limit': 200,
      });
      final data = response.data as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>)
          .map((e) => TaskItem.fromJson(e as Map<String, dynamic>))
          .toList();
      await db.upsertTasks(userId, items);
      final cursor = data['nextCursor'] as Map<String, dynamic>?;
      if (cursor != null) {
        cursorUpdatedAt = cursor['updatedAt'] as String;
        cursorId = cursor['id'] as String;
        await db.setMeta(metaKey, jsonEncode(cursor));
      }
      if (data['hasMore'] != true) break;
    }
  }
}
