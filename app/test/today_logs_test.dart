import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/storage/local_db.dart';

void main() {
  test('今日记录按本地日期持久化并支持更新删除', () async {
    final db = LocalDb();
    final path =
        '${Directory.systemTemp.path}/smart_calendar_logs_${DateTime.now().microsecondsSinceEpoch}.db';
    await db.init(path: path);
    addTearDown(() async {
      await db.db.close();
      final file = File(path);
      if (await file.exists()) await file.delete();
    });

    const userId = 'user';
    final occurredAt = DateTime(2026, 12, 14, 14, 30);
    final entry = TodayLogEntry(
      id: 'log-1',
      content: '临时确认上线细节',
      occurredAt: occurredAt,
      updatedAt: occurredAt,
      eventId: 'event-1',
    );
    await db.upsertTodayLog(userId, entry);
    await db.upsertTodayLog(
      userId,
      TodayLogEntry(
        id: 'other-day',
        content: '昨天的事',
        occurredAt: occurredAt.subtract(const Duration(days: 1)),
        updatedAt: occurredAt,
      ),
    );

    var logs = await db.todayLogs(userId, DateTime(2026, 12, 14));
    expect(logs, hasLength(1));
    expect(logs.single.content, '临时确认上线细节');
    expect(logs.single.eventId, 'event-1');

    await db.upsertTodayLog(
      userId,
      TodayLogEntry(
        id: entry.id,
        content: '已确认上线细节并同步给客户',
        occurredAt: occurredAt,
        updatedAt: occurredAt.add(const Duration(minutes: 5)),
        kind: entry.kind,
        eventId: entry.eventId,
      ),
    );
    logs = await db.todayLogs(userId, occurredAt);
    expect(logs.single.content, '已确认上线细节并同步给客户');

    await db.deleteTodayLog(userId, entry.id);
    logs = await db.todayLogs(userId, occurredAt);
    expect(logs, isEmpty);
  });

  test('任务完成和日程结果记录可序列化恢复', () {
    final entry = TodayLogEntry(
      id: 'log-2',
      content: '完成日程：产品评审',
      occurredAt: DateTime(2026, 12, 14, 16),
      updatedAt: DateTime(2026, 12, 14, 16),
      kind: TodayLogKind.eventCompleted,
      eventId: 'event-2',
      taskId: 'task-2',
    );
    final restored = TodayLogEntry.fromJson(entry.toJson());
    expect(restored.kind, TodayLogKind.eventCompleted);
    expect(restored.eventId, 'event-2');
    expect(restored.taskId, 'task-2');
    expect(restored.occurredAt.toUtc(), entry.occurredAt.toUtc());
  });
}
