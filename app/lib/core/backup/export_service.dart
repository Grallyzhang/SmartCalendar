import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:smart_calendar/core/settings/windows_settings.dart';
import 'package:smart_calendar/core/storage/local_db.dart';

class ExportService {
  final LocalDb db;
  const ExportService(this.db);

  Future<String?> exportJson(String userId, WindowsSettings settings) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '导出完整 JSON 备份',
      fileName: 'smart-calendar-${_dateFileName()}.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      lockParentWindow: true,
    );
    if (path == null) return null;
    final payload = {
      'schemaVersion': 3,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'userId': userId,
      'events':
          (await db.allEvents(userId)).map((item) => item.toJson()).toList(),
      'tasks':
          (await db.allTasks(userId)).map((item) => item.toJson()).toList(),
      'lists':
          (await db.allLists(userId)).map((item) => item.toJson()).toList(),
      'tags': (await db.allTags(userId)).map((item) => item.toJson()).toList(),
      'taskTags':
          (await db.allTaskTags(userId)).map((item) => item.toJson()).toList(),
      'reviews':
          (await db.allReviews(userId)).map((item) => item.toJson()).toList(),
      'preferences': {
        'themeReminders': {
          'beforeStart': settings.beforeStartReminders,
          'atStart': settings.startReminders,
          'ending': settings.endingReminders,
          'endingMinutes': settings.endingReminderMinutes,
          'endConfirmations': settings.endConfirmations,
        },
        'capsule': {
          'enabled': settings.capsuleEnabled,
          'pinned': settings.capsulePinned,
          'locked': settings.capsuleLocked,
          'opacity': settings.capsuleOpacity,
          'color': settings.capsuleColor,
        },
        'waterReminder': {
          'enabled': settings.waterEnabled,
          'intervalMinutes': settings.waterIntervalMinutes,
          'startMinutes': settings.waterStartMinutes,
          'endMinutes': settings.waterEndMinutes,
          'workdaysOnly': settings.waterWorkdaysOnly,
        },
      },
    };
    await File(path).writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
        flush: true);
    return path;
  }

  Future<String?> exportIcs(String userId) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: '导出 ICS 日历',
      fileName: 'smart-calendar-${_dateFileName()}.ics',
      type: FileType.custom,
      allowedExtensions: ['ics'],
      lockParentWindow: true,
    );
    if (path == null) return null;
    final events = await db.allEvents(userId);
    final buffer = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//Smart Calendar//Windows//ZH-CN')
      ..writeln('CALSCALE:GREGORIAN');
    for (final event in events) {
      buffer
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:${_escape(event.id)}@smart-calendar.local')
        ..writeln('DTSTAMP:${_utcBasic(event.updatedAt)}');
      if (event.isAllDay) {
        buffer
          ..writeln('DTSTART;VALUE=DATE:${_localDateBasic(event.localStart)}')
          ..writeln('DTEND;VALUE=DATE:${_localDateBasic(event.localEnd)}');
      } else {
        buffer
          ..writeln('DTSTART:${_utcBasic(event.startAt)}')
          ..writeln('DTEND:${_utcBasic(event.endAt)}');
      }
      buffer
        ..writeln('SUMMARY:${_escape(event.title)}')
        ..writeln('DESCRIPTION:${_escape(event.description ?? '')}')
        ..writeln('LOCATION:${_escape(event.location ?? '')}');
      if (event.recurrenceRule != null) {
        buffer.writeln('RRULE:${event.recurrenceRule}');
      }
      buffer.writeln('END:VEVENT');
    }
    buffer.writeln('END:VCALENDAR');
    await File(path).writeAsString(buffer.toString(), flush: true);
    return path;
  }
}

String _utcBasic(DateTime value) => value
    .toUtc()
    .toIso8601String()
    .replaceAll(RegExp(r'[-:]'), '')
    .replaceFirst(RegExp(r'\.\d{3}Z$'), 'Z');

String _localDateBasic(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}'
    '${value.month.toString().padLeft(2, '0')}'
    '${value.day.toString().padLeft(2, '0')}';

String _escape(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll('\n', '\\n');

String _dateFileName() {
  final now = DateTime.now();
  return '${now.year}${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
}
