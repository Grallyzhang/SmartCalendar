import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/notifications/reminder_service.dart';
import 'package:smart_calendar/core/notifications/water_reminder_service.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';

CalendarEvent _event({
  DateTime? start,
  DateTime? end,
  List<int> reminders = const [10, 0],
  bool allDay = false,
}) {
  final actualStart = start ?? DateTime(2026, 12, 14, 14);
  return CalendarEvent(
    id: 'event-1',
    title: '写方案',
    startAt: actualStart.toUtc(),
    endAt: (end ?? actualStart.add(const Duration(hours: 1))).toUtc(),
    isAllDay: allDay,
    timeZone: 'Asia/Shanghai',
    reminderMinutes: reminders,
    updatedAt: DateTime.utc(2026, 12, 14),
  );
}

void main() {
  test('生成开始前、开始时和结束确认节点', () {
    final event = _event();
    final triggers = WindowsReminderScheduler.triggersFor(
      event,
      const WindowsSettings(),
    );

    expect(triggers.map((trigger) => trigger.kind), [
      ReminderKind.beforeStart,
      ReminderKind.atStart,
      ReminderKind.ended,
    ]);
    expect(triggers[0].scheduledAt,
        event.localStart.subtract(const Duration(minutes: 10)));
    expect(triggers[1].scheduledAt, event.localStart);
    expect(triggers[2].scheduledAt, event.localEnd);
  });

  test('结束前提醒可配置且短日程不生成无效节点', () {
    final event = _event();
    final settings = const WindowsSettings(
      endingReminders: true,
      endingReminderMinutes: 5,
    );
    final triggers = WindowsReminderScheduler.triggersFor(event, settings);
    expect(
        triggers.map((trigger) => trigger.kind), contains(ReminderKind.ending));
    expect(
      triggers
          .singleWhere((trigger) => trigger.kind == ReminderKind.ending)
          .scheduledAt,
      event.localEnd.subtract(const Duration(minutes: 5)),
    );

    final shortEvent =
        _event(end: event.localStart.add(const Duration(minutes: 3)));
    final shortTriggers =
        WindowsReminderScheduler.triggersFor(shortEvent, settings);
    expect(shortTriggers.map((trigger) => trigger.kind),
        isNot(contains(ReminderKind.ending)));
  });

  test('去重键包含提醒类型和计划时间', () {
    final event = _event();
    final first = WindowsReminderScheduler.triggersFor(
      event,
      const WindowsSettings(),
    );
    final changed = WindowsReminderScheduler.triggersFor(
      _event(end: event.localEnd.add(const Duration(minutes: 15))),
      const WindowsSettings(),
    );

    expect(first[0].key, isNot(first[1].key));
    expect(first.last.key, isNot(changed.last.key));
    expect(first[0].key, first[0].key);
  });

  test('只返回校准窗口内已经到期的触发器并排序', () {
    final now = DateTime(2026, 12, 14, 14, 1);
    final due = WindowsReminderScheduler.dueTriggers(
      [_event()],
      const WindowsSettings(),
      now,
      now.subtract(const Duration(minutes: 30)),
    );

    expect(due.map((trigger) => trigger.kind), [
      ReminderKind.beforeStart,
      ReminderKind.atStart,
    ]);
  });

  test('下一次定时器选择最近的未来节点', () {
    final now = DateTime(2026, 12, 14, 13, 49);
    final next = WindowsReminderScheduler.nextTriggerAt(
      [_event()],
      const WindowsSettings(),
      now,
    );
    expect(next, DateTime(2026, 12, 14, 13, 50));
  });

  test('待复盘记录可跨重启序列化恢复', () {
    final review = PendingReview(event: _event(), dismissed: true);
    final restored = PendingReview.fromJson(review.toJson());
    expect(restored.key, review.key);
    expect(restored.event.title, '写方案');
    expect(restored.dismissed, isTrue);
  });

  test('Windows 提醒设置从本地偏好恢复', () async {
    SharedPreferences.setMockInitialValues({
      WindowsSettings.endingKey: true,
      WindowsSettings.endingMinutesKey: 10,
      WindowsSettings.closeToTrayKey: false,
      WindowsSettings.fullscreenDoNotDisturbKey: false,
    });
    final preferences = await SharedPreferences.getInstance();
    final settings = WindowsSettings.fromPreferences(preferences);
    expect(settings.endingReminders, isTrue);
    expect(settings.endingReminderMinutes, 10);
    expect(settings.closeToTray, isFalse);
    expect(settings.fullscreenDoNotDisturb, isFalse);
    expect(settings.startReminders, isTrue);
  });

  test('全天日程不生成桌面弹层节点', () {
    final triggers = WindowsReminderScheduler.triggersFor(
      _event(allDay: true),
      const WindowsSettings(endingReminders: true),
    );
    expect(triggers, isEmpty);
  });

  test('移动端喝水提醒按间隔和生效时段生成', () {
    final reminders = WaterReminderScheduler.upcoming(
      settings: const WindowsSettings(
        waterEnabled: true,
        waterIntervalMinutes: 60,
        waterStartMinutes: 540,
        waterEndMinutes: 780,
      ),
      first: DateTime(2026, 12, 14, 10),
      now: DateTime(2026, 12, 14, 9, 30),
      horizon: const Duration(days: 1),
    );

    expect(reminders.take(3), [
      DateTime(2026, 12, 14, 10),
      DateTime(2026, 12, 14, 11),
      DateTime(2026, 12, 14, 12),
    ]);
    expect(reminders[3], DateTime(2026, 12, 15, 9));
  });

  test('仅工作日的喝水提醒跳过周末', () {
    final reminders = WaterReminderScheduler.upcoming(
      settings: const WindowsSettings(
        waterEnabled: true,
        waterIntervalMinutes: 60,
        waterStartMinutes: 540,
        waterEndMinutes: 1320,
        waterWorkdaysOnly: true,
      ),
      first: DateTime(2026, 12, 18, 21, 30),
      now: DateTime(2026, 12, 18, 21),
      horizon: const Duration(days: 4),
    );

    expect(reminders.take(3), [
      DateTime(2026, 12, 18, 21, 30),
      DateTime(2026, 12, 21, 9),
      DateTime(2026, 12, 21, 10),
    ]);
    expect(
      reminders.any((item) => item.weekday > DateTime.friday),
      isFalse,
    );
  });

  test('关闭喝水提醒后不生成移动端通知', () {
    final reminders = WaterReminderScheduler.upcoming(
      settings: const WindowsSettings(),
      first: DateTime(2026, 12, 14, 10),
      now: DateTime(2026, 12, 14, 9),
    );

    expect(reminders, isEmpty);
  });
}
