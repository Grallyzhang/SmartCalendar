import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/storage/local_db.dart';
import 'package:smart_calendar/features/review/application/review_controller.dart';

void main() {
  test('离线回顾统计今日事项且排除长期清单', () async {
    final db = LocalDb();
    final path =
        '${Directory.systemTemp.path}/smart_calendar_review_${DateTime.now().microsecondsSinceEpoch}.db';
    await db.init(path: path);
    addTearDown(() async {
      await db.db.close();
      final file = File(path);
      if (await file.exists()) await file.delete();
    });
    const userId = 'user';
    final now = DateTime(2026, 12, 14, 21, 30);
    await db.upsertEvents(userId, [
      CalendarEvent(
        id: 'event',
        taskId: 'done',
        title: '已完成日程',
        startAt: DateTime(2026, 12, 14, 9).toUtc(),
        endAt: DateTime(2026, 12, 14, 10).toUtc(),
        isAllDay: false,
        timeZone: 'Asia/Shanghai',
        updatedAt: DateTime(2026, 12, 14),
      ),
    ]);
    await db.upsertTasks(userId, [
      TaskItem(
          id: 'done',
          title: '完成',
          status: 'DONE',
          updatedAt: DateTime(2026, 12, 14)),
      TaskItem(
          id: 'my-day',
          title: '今日待办',
          myDayDate: DateTime(2026, 12, 14),
          estimatedMinutes: 30,
          updatedAt: DateTime(2026, 12, 14)),
      TaskItem(
          id: 'long-term',
          title: '长期清单',
          listId: 'shopping',
          updatedAt: DateTime(2026, 12, 14)),
    ]);

    final review = await LocalReviewGenerator.generate(db, userId, now);
    expect(review.source, 'CLIENT_LOCAL');
    expect(review.plannedCount, 2);
    expect(review.completedCount, 1);
    expect(review.unfinishedCount, 1);
    expect(review.estimatedMinutes, 90);
    expect(review.actualMinutes, 60);
    expect(review.nextDayFirstTask, '今日待办');
  });
}
