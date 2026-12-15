import 'package:smart_calendar/core/models/models.dart';

List<CalendarEvent> expandEventOccurrences(
  CalendarEvent event,
  DateTime rangeStart,
  DateTime rangeEnd,
) {
  if (!rangeEnd.isAfter(rangeStart) || !event.endAt.isAfter(event.startAt)) {
    return const [];
  }
  final ruleText = event.recurrenceRule;
  if (ruleText == null || ruleText.isEmpty) {
    return event.startAt.isBefore(rangeEnd) && event.endAt.isAfter(rangeStart)
        ? [event]
        : const [];
  }
  final rule = _parseRule(ruleText);
  final start = event.localStart;
  final localRangeStart = rangeStart.toLocal();
  final localRangeEnd = rangeEnd.toLocal();
  final until = _parseUntil(rule['UNTIL']);
  final interval = int.tryParse(rule['INTERVAL'] ?? '') ?? 1;
  final countLimit = int.tryParse(rule['COUNT'] ?? '');
  final frequency = rule['FREQ'];
  final selectedWeekdays = (rule['BYDAY']?.split(',') ?? const [])
      .map(_weekdayNumber)
      .whereType<int>()
      .toSet();
  if (selectedWeekdays.isEmpty) selectedWeekdays.add(start.weekday);
  final baseWeek = start.subtract(Duration(days: start.weekday - 1));
  var cursor = start;
  var scannedDays = 0;
  var occurrenceCount = 0;
  final duration = event.localEnd.difference(start);
  final occurrences = <CalendarEvent>[];

  if (countLimit == null) {
    if (frequency == 'DAILY') {
      final days =
          _dateOnly(localRangeStart).difference(_dateOnly(start)).inDays;
      final steps = days ~/ interval;
      if (steps > 0) cursor = start.add(Duration(days: steps * interval));
    } else {
      final weeks = _dateOnly(localRangeStart)
              .subtract(Duration(days: localRangeStart.weekday - 1))
              .difference(_dateOnly(baseWeek))
              .inDays ~/
          7;
      final alignedWeeks = (weeks ~/ interval) * interval;
      if (alignedWeeks > 0) {
        cursor = baseWeek.add(Duration(days: alignedWeeks * 7));
      }
    }
  }

  while (cursor.isBefore(localRangeEnd) &&
      (until == null || !cursor.isAfter(until)) &&
      scannedDays <= 100000) {
    final weekDifference = _dateOnly(cursor)
            .subtract(Duration(days: cursor.weekday - 1))
            .difference(_dateOnly(baseWeek))
            .inDays ~/
        7;
    final matches = frequency == 'DAILY' ||
        (frequency == 'WEEKLY' &&
            selectedWeekdays.contains(cursor.weekday) &&
            weekDifference % interval == 0);
    if (matches && !cursor.isBefore(start)) {
      occurrenceCount += 1;
      if (countLimit != null && occurrenceCount > countLimit) break;
      final occurrenceEnd = cursor.add(duration);
      if (cursor.isBefore(localRangeEnd) &&
          occurrenceEnd.isAfter(localRangeStart)) {
        occurrences
            .add(event.asOccurrence(cursor.toUtc(), occurrenceEnd.toUtc()));
      }
    }
    if (countLimit != null && occurrenceCount >= countLimit) break;
    final next = frequency == 'DAILY'
        ? cursor.add(Duration(days: interval))
        : cursor.add(const Duration(days: 1));
    scannedDays += next.difference(cursor).inDays;
    cursor = next;
  }
  return occurrences;
}

List<CalendarEvent> expandEventsInRange(
  Iterable<CalendarEvent> events,
  DateTime rangeStart,
  DateTime rangeEnd,
) {
  return events
      .expand((event) => expandEventOccurrences(event, rangeStart, rangeEnd))
      .toList()
    ..sort((a, b) => a.startAt.compareTo(b.startAt));
}

Map<String, String> _parseRule(String value) {
  final entries = value.toUpperCase().replaceFirst('RRULE:', '').split(';');
  return {
    for (final entry in entries)
      if (entry.contains('=')) entry.split('=')[0]: entry.split('=')[1],
  };
}

DateTime? _parseUntil(String? value) {
  if (value == null) return null;
  if (RegExp(r'^\d{8}$').hasMatch(value)) {
    final date = DateTime.parse('${value.substring(0, 4)}-'
        '${value.substring(4, 6)}-${value.substring(6, 8)}');
    return DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
  }
  return DateTime.tryParse(value)?.toLocal();
}

int? _weekdayNumber(String value) => switch (value) {
      'MO' => DateTime.monday,
      'TU' => DateTime.tuesday,
      'WE' => DateTime.wednesday,
      'TH' => DateTime.thursday,
      'FR' => DateTime.friday,
      'SA' => DateTime.saturday,
      'SU' => DateTime.sunday,
      _ => null,
    };

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
