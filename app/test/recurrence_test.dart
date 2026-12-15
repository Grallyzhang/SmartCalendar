import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/utils/recurrence.dart';

CalendarEvent event(String rule, DateTime start, DateTime end) => CalendarEvent(
      id: 'repeat',
      title: '固定学习',
      startAt: start.toUtc(),
      endAt: end.toUtc(),
      isAllDay: false,
      timeZone: 'Asia/Shanghai',
      recurrenceRule: rule,
      updatedAt: DateTime.utc(2026),
    );

void main() {
  test('周一三五在八天范围展开四次', () {
    final result = expandEventOccurrences(
      event('FREQ=WEEKLY;BYDAY=MO,WE,FR', DateTime(2026, 12, 14, 19),
          DateTime(2026, 12, 14, 19, 45)),
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 22),
    );
    expect(result.length, 4);
    expect(result.map((item) => item.localStart.day), [14, 16, 18, 21]);
    expect(result.first.instanceStartAt, result.first.startAt);
  });

  test('每日间隔和COUNT限制正确', () {
    final result = expandEventOccurrences(
      event('FREQ=DAILY;INTERVAL=2;COUNT=3', DateTime(2026, 12, 14, 9),
          DateTime(2026, 12, 14, 10)),
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 31),
    );
    expect(result.map((item) => item.localStart.day), [14, 16, 18]);
  });

  test('普通日程不重复', () {
    final result = expandEventOccurrences(
      event('', DateTime(2026, 12, 14, 9), DateTime(2026, 12, 14, 10)),
      DateTime(2026, 12, 14),
      DateTime(2026, 12, 22),
    );
    expect(result.length, 1);
  });
}
