import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:smart_calendar/core/models/models.dart';

/// 日程提醒：Android 使用系统定时通知；Windows 在应用运行时通过轮询发系统通知。
class ReminderService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  Timer? _windowsTimer;
  final Set<String> _sentKeys = {};
  List<CalendarEvent> Function()? _windowsEventsProvider;

  Future<void> init() async {
    if (Platform.isAndroid) {
      const settings = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(const InitializationSettings(android: settings));
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } else if (Platform.isWindows) {
      await localNotifier.setup(appName: '智能日历');
    }
  }

  /// Windows 应用内提醒：提供当前缓存日程，轮询到点提醒
  void startWindowsLoop(List<CalendarEvent> Function() eventsProvider) {
    if (!Platform.isWindows) return;
    _windowsEventsProvider = eventsProvider;
    _windowsTimer?.cancel();
    _windowsTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkWindowsReminders());
  }

  void stop() {
    _windowsTimer?.cancel();
    _windowsTimer = null;
  }

  /// 同步/编辑后重排未来提醒（Android）
  Future<void> rescheduleAll(List<CalendarEvent> allEvents) async {
    if (!Platform.isAndroid) return;
    await _plugin.cancelAll();
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 60));
    int count = 0;
    for (final event in allEvents) {
      if (event.isDeleted || event.reminderMinutes.isEmpty) continue;
      for (var i = 0; i < event.reminderMinutes.length; i++) {
        final minutes = event.reminderMinutes[i];
        final trigger = event.startAt.toLocal().subtract(Duration(minutes: minutes));
        if (trigger.isBefore(now) || trigger.isAfter(horizon)) continue;
        if (++count > 100) return;
        await _plugin.zonedSchedule(
          _notificationId(event.id, i),
          event.title,
          _bodyFor(event, minutes),
          tz.TZDateTime.from(trigger, tz.local),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'calendar_reminders',
              '日程提醒',
              channelDescription: '日程开始前提醒',
              importance: Importance.high,
              priority: Priority.high,
            ),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
    }
  }

  void _checkWindowsReminders() {
    final provider = _windowsEventsProvider;
    if (provider == null) return;
    final now = DateTime.now();
    for (final event in provider()) {
      if (event.isDeleted) continue;
      for (final minutes in event.reminderMinutes) {
        final trigger = event.startAt.toLocal().subtract(Duration(minutes: minutes));
        final key = '${event.id}_$minutes';
        if (_sentKeys.contains(key)) continue;
        if (now.isAfter(trigger) && now.isBefore(trigger.add(const Duration(minutes: 2)))) {
          _sentKeys.add(key);
          final notification = LocalNotification(
            title: event.title,
            body: _bodyFor(event, minutes),
          );
          notification.show();
        }
      }
    }
  }

  String _bodyFor(CalendarEvent event, int minutes) {
    final time =
        '${event.localStart.hour.toString().padLeft(2, '0')}:${event.localStart.minute.toString().padLeft(2, '0')}';
    return minutes == 0 ? '$time 开始' : '$minutes 分钟后（$time）开始';
  }

  int _notificationId(String eventId, int reminderIndex) {
    var hash = 0;
    for (final code in eventId.codeUnits) {
      hash = 0x1fffffff & (hash * 31 + code);
    }
    return (hash * 8 + reminderIndex) & 0x7fffffff;
  }
}
