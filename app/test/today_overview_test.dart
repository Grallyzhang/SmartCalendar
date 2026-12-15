import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/today/application/today_controller.dart';

CalendarEvent buildEvent(
  String id,
  DateTime start,
  DateTime end, {
  bool isAllDay = false,
  bool deleted = false,
  String? taskId,
}) {
  return CalendarEvent(
    id: id,
    taskId: taskId,
    title: id,
    startAt: start,
    endAt: end,
    isAllDay: isAllDay,
    timeZone: 'Asia/Shanghai',
    updatedAt: DateTime(2026, 1, 1),
    deletedAt: deleted ? DateTime(2026, 1, 2) : null,
  );
}

TaskItem buildTask(
  String id, {
  String? parentId,
  String status = 'TODO',
  int priority = 0,
  DateTime? dueAt,
  DateTime? myDayDate,
  DateTime? updatedAt,
  bool deleted = false,
}) {
  return TaskItem(
    id: id,
    parentId: parentId,
    title: id,
    status: status,
    priority: priority,
    dueAt: dueAt,
    myDayDate: myDayDate,
    updatedAt: updatedAt ?? DateTime(2026, 12, 1),
    deletedAt: deleted ? DateTime(2026, 12, 2) : null,
  );
}

List<String> eventIds(List<CalendarEvent> events) =>
    events.map((event) => event.id).toList();
List<String> taskIds(List<TaskItem> tasks) =>
    tasks.map((task) => task.id).toList();

void main() {
  group('TodayOverview.resolve', () {
    test('当前事项默认取最早开始者，有效手动选择优先，无效选择回退', () {
      final now = DateTime(2026, 12, 14, 10, 30);
      final earlier = buildEvent(
        'earlier',
        DateTime(2026, 12, 14, 9),
        DateTime(2026, 12, 14, 11),
      );
      final later = buildEvent(
        'later',
        DateTime(2026, 12, 14, 10),
        DateTime(2026, 12, 14, 12),
      );
      final deleted = buildEvent(
        'deleted',
        DateTime(2026, 12, 14, 9, 30),
        DateTime(2026, 12, 14, 12),
        deleted: true,
      );
      final events = [later, deleted, earlier];

      final defaultOverview =
          TodayOverview.resolve(events: events, tasks: const [], now: now);
      expect(eventIds(defaultOverview.currentEvents), ['earlier', 'later']);
      expect(defaultOverview.currentEvent?.id, 'earlier');

      final selectedOverview = TodayOverview.resolve(
        events: events,
        tasks: const [],
        now: now,
        selectedEventId: 'later',
      );
      expect(selectedOverview.currentEvent?.id, 'later');
      expect(eventIds(selectedOverview.currentEvents), ['earlier', 'later']);

      final fallbackOverview = TodayOverview.resolve(
        events: events,
        tasks: const [],
        now: now,
        selectedEventId: 'deleted',
      );
      expect(fallbackOverview.currentEvent?.id, 'earlier');
    });

    test('当前事项进度和剩余时间按本地起止时间计算', () {
      final overview = TodayOverview.resolve(
        events: [
          buildEvent(
            'focus',
            DateTime(2026, 12, 14, 9),
            DateTime(2026, 12, 14, 11),
          ),
        ],
        tasks: const [],
        now: DateTime(2026, 12, 14, 10),
      );

      expect(overview.currentEvent?.id, 'focus');
      expect(overview.currentProgress, closeTo(0.5, 0.000001));
      expect(overview.currentRemaining, const Duration(hours: 1));
    });

    test('当前事项保留关联任务及完成状态', () {
      final event = buildEvent(
        'focus',
        DateTime(2026, 12, 14, 9),
        DateTime(2026, 12, 14, 11),
        taskId: 'linked-task',
      );
      final pending = TodayOverview.resolve(
        events: [event],
        tasks: [buildTask('linked-task')],
        now: DateTime(2026, 12, 14, 10),
      );
      expect(pending.currentTask?.id, 'linked-task');
      expect(pending.currentTask?.isDone, isFalse);

      final completed = TodayOverview.resolve(
        events: [event],
        tasks: [buildTask('linked-task', status: 'DONE')],
        now: DateTime(2026, 12, 14, 10),
      );
      expect(completed.currentTask?.isDone, isTrue);
    });

    test('下一项选择未来非全天日程中最早开始者', () {
      final overview = TodayOverview.resolve(
        events: [
          buildEvent(
            'tomorrow',
            DateTime(2026, 12, 15, 9),
            DateTime(2026, 12, 15, 10),
          ),
          buildEvent(
            'later',
            DateTime(2026, 12, 14, 16),
            DateTime(2026, 12, 14, 17),
          ),
          buildEvent(
            'deleted',
            DateTime(2026, 12, 14, 13),
            DateTime(2026, 12, 14, 14),
            deleted: true,
          ),
          buildEvent(
            'soon',
            DateTime(2026, 12, 14, 14),
            DateTime(2026, 12, 14, 15),
          ),
          buildEvent(
            'all-day',
            DateTime(2026, 12, 15),
            DateTime(2026, 12, 16),
            isAllDay: true,
          ),
          buildEvent(
            'past',
            DateTime(2026, 12, 14, 8),
            DateTime(2026, 12, 14, 9),
          ),
        ],
        tasks: const [],
        now: DateTime(2026, 12, 14, 12),
      );

      expect(overview.nextEvent?.id, 'soon');
    });

    test('跨天日程按本地重叠区间进入今天，全天优先且排除边界和删除项', () {
      final overview = TodayOverview.resolve(
        events: [
          buildEvent(
            'later',
            DateTime(2026, 12, 14, 8),
            DateTime(2026, 12, 14, 9),
          ),
          buildEvent(
            'cross-day',
            DateTime(2026, 12, 13, 23),
            DateTime(2026, 12, 14, 1),
          ),
          buildEvent(
            'all-day',
            DateTime(2026, 12, 14),
            DateTime(2026, 12, 15),
            isAllDay: true,
          ),
          buildEvent(
            'ended-at-midnight',
            DateTime(2026, 12, 13, 23),
            DateTime(2026, 12, 14),
          ),
          buildEvent(
            'starts-next-midnight',
            DateTime(2026, 12, 15),
            DateTime(2026, 12, 15, 1),
          ),
          buildEvent(
            'deleted',
            DateTime(2026, 12, 13, 22),
            DateTime(2026, 12, 14, 2),
            deleted: true,
          ),
        ],
        tasks: const [],
        now: DateTime(2026, 12, 14, 0, 30),
      );

      expect(eventIds(overview.todayEvents), ['all-day', 'cross-day', 'later']);
      expect(overview.currentEvent?.id, 'cross-day');
    });

    test('全天日程不会成为当前事项', () {
      final overview = TodayOverview.resolve(
        events: [
          buildEvent(
            'all-day',
            DateTime(2026, 12, 14),
            DateTime(2026, 12, 15),
            isAllDay: true,
          ),
          buildEvent(
            'future',
            DateTime(2026, 12, 14, 11),
            DateTime(2026, 12, 14, 12),
          ),
        ],
        tasks: const [],
        now: DateTime(2026, 12, 14, 10),
      );

      expect(eventIds(overview.todayEvents), ['all-day', 'future']);
      expect(overview.currentEvents, isEmpty);
      expect(overview.currentEvent, isNull);
      expect(overview.currentProgress, 0);
      expect(overview.currentRemaining, Duration.zero);
    });

    test('任务分为今日、逾期和未安排并按优先级及时间排序', () {
      final overview = TodayOverview.resolve(
        events: const [],
        tasks: [
          buildTask(
            'today-late',
            priority: 1,
            dueAt: DateTime(2026, 12, 14, 18),
          ),
          buildTask(
            'overdue',
            priority: 1,
            dueAt: DateTime(2026, 12, 13, 23, 59),
          ),
          buildTask('unscheduled',
              priority: 1,
              myDayDate: DateTime(2026, 12, 14),
              updatedAt: DateTime(2026, 12, 10)),
          buildTask('long-term', priority: 3),
          buildTask(
            'today-high',
            priority: 3,
            dueAt: DateTime(2026, 12, 14, 20),
          ),
          buildTask(
            'today-early',
            priority: 1,
            dueAt: DateTime(2026, 12, 14, 9),
          ),
          buildTask(
            'overdue-high',
            priority: 2,
            dueAt: DateTime(2026, 12, 13, 1),
          ),
          buildTask('unscheduled-high',
              priority: 2,
              myDayDate: DateTime(2026, 12, 14),
              updatedAt: DateTime(2026, 12, 9)),
          buildTask('tomorrow', dueAt: DateTime(2026, 12, 15)),
        ],
        now: DateTime(2026, 12, 14, 12),
      );

      expect(taskIds(overview.dueTasks),
          ['today-high', 'today-early', 'today-late']);
      expect(taskIds(overview.overdueTasks), ['overdue-high', 'overdue']);
      expect(taskIds(overview.unscheduledTasks),
          ['unscheduled-high', 'unscheduled']);
      expect(taskIds(overview.dueTasks), isNot(contains('tomorrow')));
      expect(taskIds(overview.unscheduledTasks), isNot(contains('long-term')));
    });

    test('任务分类过滤已完成、已删除和子任务', () {
      final overview = TodayOverview.resolve(
        events: const [],
        tasks: [
          buildTask('root-today', dueAt: DateTime(2026, 12, 14, 15)),
          buildTask(
            'done-today',
            status: 'DONE',
            dueAt: DateTime(2026, 12, 14, 15),
          ),
          buildTask(
            'child-today',
            parentId: 'root-today',
            dueAt: DateTime(2026, 12, 14, 15),
          ),
          buildTask(
            'deleted-today',
            dueAt: DateTime(2026, 12, 14, 15),
            deleted: true,
          ),
          buildTask('root-overdue', dueAt: DateTime(2026, 12, 13, 15)),
          buildTask(
            'done-overdue',
            status: 'DONE',
            dueAt: DateTime(2026, 12, 13, 15),
          ),
          buildTask(
            'child-overdue',
            parentId: 'root-overdue',
            dueAt: DateTime(2026, 12, 13, 15),
          ),
          buildTask('root-unscheduled', myDayDate: DateTime(2026, 12, 14)),
          buildTask('long-term-root'),
          buildTask('done-unscheduled', status: 'DONE'),
          buildTask('child-unscheduled', parentId: 'root-unscheduled'),
          buildTask('deleted-unscheduled', deleted: true),
        ],
        now: DateTime(2026, 12, 14, 12),
      );

      expect(taskIds(overview.dueTasks), ['root-today']);
      expect(taskIds(overview.overdueTasks), ['root-overdue']);
      expect(taskIds(overview.unscheduledTasks), ['root-unscheduled']);
    });
  });

  test('todayControllerProvider 保存并清除当前事项选择', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(todayControllerProvider), isNull);
    container
        .read(todayControllerProvider.notifier)
        .selectCurrentEvent('later');
    expect(container.read(todayControllerProvider), 'later');
    container.read(todayControllerProvider.notifier).selectCurrentEvent(null);
    expect(container.read(todayControllerProvider), isNull);
  });
}
