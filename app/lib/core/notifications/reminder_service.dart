import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:smart_calendar/core/desktop/taskbar_service.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';
import 'package:smart_calendar/core/utils/recurrence.dart';
import 'package:smart_calendar/core/storage/local_db.dart';

enum ReminderKind { beforeStart, atStart, ending, ended }

enum ReviewNotificationAction { completed, incomplete, later }

class ReminderTrigger {
  final CalendarEvent event;
  final ReminderKind kind;
  final DateTime scheduledAt;
  final int? minutes;

  const ReminderTrigger({
    required this.event,
    required this.kind,
    required this.scheduledAt,
    this.minutes,
  });

  String get key =>
      '${event.id}:${kind.name}:${scheduledAt.toUtc().toIso8601String()}:${minutes ?? ''}';
}

abstract final class WindowsReminderScheduler {
  static List<ReminderTrigger> triggersFor(
    CalendarEvent event,
    WindowsSettings settings,
  ) {
    if (event.isDeleted || event.isAllDay) return const [];
    final triggers = <ReminderTrigger>[];
    if (settings.beforeStartReminders) {
      for (final minutes in event.reminderMinutes) {
        if (minutes <= 0) continue;
        triggers.add(ReminderTrigger(
          event: event,
          kind: ReminderKind.beforeStart,
          scheduledAt: event.localStart.subtract(Duration(minutes: minutes)),
          minutes: minutes,
        ));
      }
    }
    if (settings.startReminders) {
      triggers.add(ReminderTrigger(
        event: event,
        kind: ReminderKind.atStart,
        scheduledAt: event.localStart,
        minutes: 0,
      ));
    }
    if (settings.endingReminders) {
      final trigger = event.localEnd
          .subtract(Duration(minutes: settings.endingReminderMinutes));
      if (trigger.isAfter(event.localStart)) {
        triggers.add(ReminderTrigger(
          event: event,
          kind: ReminderKind.ending,
          scheduledAt: trigger,
          minutes: settings.endingReminderMinutes,
        ));
      }
    }
    if (settings.endConfirmations) {
      triggers.add(ReminderTrigger(
        event: event,
        kind: ReminderKind.ended,
        scheduledAt: event.localEnd,
      ));
    }
    return triggers;
  }

  static List<ReminderTrigger> dueTriggers(
    Iterable<CalendarEvent> events,
    WindowsSettings settings,
    DateTime now,
    DateTime since,
  ) {
    final triggers = <ReminderTrigger>[];
    for (final event in events) {
      triggers.addAll(triggersFor(event, settings));
    }
    return triggers.where((trigger) {
      return !trigger.scheduledAt.isAfter(now) &&
          !trigger.scheduledAt.isBefore(since);
    }).toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  }

  static DateTime? nextTriggerAt(
    Iterable<CalendarEvent> events,
    WindowsSettings settings,
    DateTime now,
  ) {
    DateTime? next;
    for (final event in events) {
      for (final trigger in triggersFor(event, settings)) {
        if (!trigger.scheduledAt.isAfter(now)) continue;
        if (next == null || trigger.scheduledAt.isBefore(next)) {
          next = trigger.scheduledAt;
        }
      }
    }
    return next;
  }
}

class PendingReview {
  final CalendarEvent event;
  final bool dismissed;

  const PendingReview({required this.event, this.dismissed = false});

  String get key => '${event.id}:${event.endAt.toUtc().toIso8601String()}';

  PendingReview copyWith({bool? dismissed}) =>
      PendingReview(event: event, dismissed: dismissed ?? this.dismissed);

  Map<String, dynamic> toJson() => {
        'event': event.toJson(),
        'dismissed': dismissed,
      };

  factory PendingReview.fromJson(Map<String, dynamic> json) => PendingReview(
        event: CalendarEvent.fromJson(json['event'] as Map<String, dynamic>),
        dismissed: json['dismissed'] as bool? ?? false,
      );
}

/// Android 使用系统定时通知；Windows 使用独立调度、持久化去重和恢复校准。
class ReminderService {
  ReminderService(this._localDb);

  final LocalDb _localDb;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Timer? _nextWindowsTimer;
  Timer? _calibrationTimer;
  SharedPreferences? _preferences;
  String? _windowsUserId;
  DateTime _lastWindowsCheck = DateTime.now();
  bool _hasCalibrated = false;
  bool _refreshing = false;
  Set<String> _sentKeys = <String>{};
  List<PendingReview> _pendingReviews = [];
  final _pendingController = StreamController<List<PendingReview>>.broadcast();
  final _handlingReviewKeys = <String>{};

  void Function()? onOpenApp;
  Future<bool> Function(PendingReview review, ReviewNotificationAction action)?
      onReviewAction;

  List<PendingReview> get pendingReviews => List.unmodifiable(_pendingReviews);

  Stream<List<PendingReview>> get pendingReviewsStream async* {
    yield pendingReviews;
    yield* _pendingController.stream;
  }

  Future<void> init() async {
    _preferences ??= await SharedPreferences.getInstance();
    if (Platform.isAndroid) {
      const settings = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
        const InitializationSettings(android: settings),
        onDidReceiveNotificationResponse: (_) => onOpenApp?.call(),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } else if (Platform.isWindows) {
      await localNotifier.setup(appName: '智能日历');
      _preferences = await SharedPreferences.getInstance();
    }
  }

  Future<void> startWindowsLoop(String userId) async {
    if (!Platform.isWindows) return;
    _nextWindowsTimer?.cancel();
    _calibrationTimer?.cancel();
    _windowsUserId = userId;
    _preferences ??= await SharedPreferences.getInstance();
    _loadWindowsState(userId);
    _lastWindowsCheck = DateTime.now();
    _hasCalibrated = false;
    await refreshWindows();
    _calibrationTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(refreshWindows()),
    );
  }

  void stop() {
    _nextWindowsTimer?.cancel();
    _calibrationTimer?.cancel();
    _nextWindowsTimer = null;
    _calibrationTimer = null;
    _windowsUserId = null;
  }

  Future<void> refreshWindows() async {
    final userId = _windowsUserId;
    if (!Platform.isWindows || userId == null || _refreshing) return;
    _refreshing = true;
    try {
      final now = DateTime.now();
      final rangeStart = now.subtract(const Duration(days: 7));
      final rangeEnd = now.add(const Duration(days: 60));
      final events = expandEventsInRange(
        await _localDb.eventsInRange(userId, rangeStart, rangeEnd),
        rangeStart,
        rangeEnd,
      );
      final tasks = await _localDb.allTasks(userId);
      final preferences =
          _preferences ??= await SharedPreferences.getInstance();
      final settings = WindowsSettings.fromPreferences(preferences);
      final fullscreenDnd = settings.fullscreenDoNotDisturb &&
          await TaskbarService().isForegroundFullscreen();
      await _processWindowsTriggers(
          events, tasks, settings, now, fullscreenDnd);
      _scheduleNextWindowsTrigger(events, settings, now);
      _lastWindowsCheck = now;
      _hasCalibrated = true;
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _processWindowsTriggers(
    List<CalendarEvent> events,
    List<TaskItem> tasks,
    WindowsSettings settings,
    DateTime now,
    bool fullscreenDnd,
  ) async {
    final resumed =
        now.difference(_lastWindowsCheck) > const Duration(seconds: 90);
    final due = WindowsReminderScheduler.dueTriggers(
      events,
      settings,
      now,
      now.subtract(const Duration(hours: 2)),
    );
    final fresh = due.where((trigger) => !_sentKeys.contains(trigger.key));
    final notifications = <ReminderTrigger>[];
    final completedTasks = <String>{
      for (final task in tasks)
        if (task.isDone) task.id,
    };
    final resolvedCount = _pendingReviews.length;
    _pendingReviews = _pendingReviews.where((review) {
      final taskId = review.event.taskId;
      return taskId == null || !completedTasks.contains(taskId);
    }).toList();
    if (resolvedCount != _pendingReviews.length) {
      await _savePendingReviews();
      _emitPendingReviews();
    }

    for (final trigger in fresh) {
      _sentKeys.add(trigger.key);
      if (trigger.kind == ReminderKind.ended) {
        final taskId = trigger.event.taskId;
        if (taskId != null && completedTasks.contains(taskId)) continue;
        await _addPendingReview(trigger.event);
        if (_hasCalibrated && !settings.doNotDisturb && !fullscreenDnd) {
          _showReviewNotification(PendingReview(event: trigger.event));
        }
        continue;
      }
      final age = now.difference(trigger.scheduledAt);
      if (!_hasCalibrated && age > const Duration(seconds: 90)) continue;
      final valid = switch (trigger.kind) {
        ReminderKind.beforeStart => now
            .isBefore(trigger.event.localStart.add(const Duration(minutes: 2))),
        ReminderKind.atStart => now.isBefore(trigger.event.localEnd),
        ReminderKind.ending => now.isBefore(trigger.event.localEnd),
        ReminderKind.ended => false,
      };
      if (valid && age <= const Duration(minutes: 15)) {
        notifications.add(trigger);
      }
    }

    if (settings.doNotDisturb || fullscreenDnd) {
      // 免打扰期间只记录去重键，不在结束后集中补发。
    } else if (notifications.length > 1 && resumed) {
      _showWindowsNotification(
        '智能日历提醒',
        '${notifications.length} 项日程提醒已错过，请在今天页查看。',
      );
    } else {
      for (final trigger in notifications) {
        _showTriggerNotification(trigger);
      }
    }
    await _saveSentKeys();
  }

  void _scheduleNextWindowsTrigger(
    List<CalendarEvent> events,
    WindowsSettings settings,
    DateTime now,
  ) {
    _nextWindowsTimer?.cancel();
    final next = WindowsReminderScheduler.nextTriggerAt(events, settings, now);
    if (next == null) return;
    var delay = next.difference(now);
    if (delay < const Duration(milliseconds: 100)) {
      delay = const Duration(milliseconds: 100);
    }
    _nextWindowsTimer = Timer(delay, () => unawaited(refreshWindows()));
  }

  void _showTriggerNotification(ReminderTrigger trigger) {
    final event = trigger.event;
    final title = switch (trigger.kind) {
      ReminderKind.beforeStart => '即将开始：${event.title}',
      ReminderKind.atStart => '现在开始：${event.title}',
      ReminderKind.ending => '即将结束：${event.title}',
      ReminderKind.ended => '待确认：${event.title}',
    };
    _showWindowsNotification(
      title,
      _bodyFor(event, trigger.minutes ?? 0, trigger.kind),
    );
  }

  void _showReviewNotification(PendingReview review) {
    final notification = LocalNotification(
      title: '日程已结束：${review.event.title}',
      body: '完成了吗？可直接选择结果，稍后确认不会重复提醒。',
      actions: [
        LocalNotificationAction(text: '已完成'),
        LocalNotificationAction(text: '未完成'),
        LocalNotificationAction(text: '稍后确认'),
      ],
    );
    notification.onClick = () => onOpenApp?.call();
    notification.onClickAction = (index) {
      if (index < 0 || index >= ReviewNotificationAction.values.length) return;
      unawaited(_handleReviewAction(
        review,
        ReviewNotificationAction.values[index],
      ));
    };
    unawaited(notification.show());
  }

  Future<void> _handleReviewAction(
    PendingReview review,
    ReviewNotificationAction action,
  ) async {
    if (!_handlingReviewKeys.add(review.key)) return;
    try {
      final handler = onReviewAction;
      if (handler == null) {
        onOpenApp?.call();
        return;
      }
      final succeeded = await handler(review, action);
      if (!succeeded) {
        _showWindowsNotification('未能更新日程', '请打开今天页重试完成确认。');
      }
    } finally {
      _handlingReviewKeys.remove(review.key);
    }
  }

  void showDesktopNotification(String title, String body) {
    _showWindowsNotification(title, body);
  }

  void showWaterNotification(String title, String body) {
    if (Platform.isAndroid) {
      unawaited(_plugin.show(
        199999999,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'water_reminders',
            '喝水提醒',
            channelDescription: '按设定间隔提醒喝水',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      ));
      return;
    }
    _showWindowsNotification(title, body);
  }

  Future<void> rescheduleWaterReminders(List<DateTime> reminders) async {
    if (!Platform.isAndroid) return;
    final preferences = _preferences ??= await SharedPreferences.getInstance();
    const idsKey = 'android_water_notification_ids';
    final previous = preferences.getStringList(idsKey) ?? const [];
    for (final rawId in previous) {
      await _plugin.cancel(int.parse(rawId));
    }
    final ids = <String>[];
    for (final trigger in reminders.take(250)) {
      final id = 200000000 + ids.length;
      await _plugin.zonedSchedule(
        id,
        '该喝水了',
        '喝一点水，再继续当前事项。',
        tz.TZDateTime.from(trigger, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'water_reminders',
            '喝水提醒',
            channelDescription: '按设定间隔提醒喝水',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
      ids.add(id.toString());
    }
    await preferences.setStringList(idsKey, ids);
  }

  void _showWindowsNotification(String title, String body) {
    final notification = LocalNotification(title: title, body: body);
    notification.onClick = () => onOpenApp?.call();
    unawaited(notification.show());
  }

  Future<void> _addPendingReview(CalendarEvent event) async {
    final review = PendingReview(event: event);
    final existing = _pendingReviews.any((item) => item.key == review.key);
    if (existing) return;
    _pendingReviews = [..._pendingReviews, review]
      ..sort((a, b) => b.event.endAt.compareTo(a.event.endAt));
    await _savePendingReviews();
    _emitPendingReviews();
  }

  Future<void> dismissReview(String key) async {
    _pendingReviews = [
      for (final review in _pendingReviews)
        if (review.key == key) review.copyWith(dismissed: true) else review,
    ];
    await _savePendingReviews();
    _emitPendingReviews();
  }

  Future<void> resolveReview(String key) async {
    _pendingReviews =
        _pendingReviews.where((review) => review.key != key).toList();
    await _savePendingReviews();
    _emitPendingReviews();
  }

  Future<void> resolveEventReviews(String eventId) async {
    _pendingReviews =
        _pendingReviews.where((review) => review.event.id != eventId).toList();
    await _savePendingReviews();
    _emitPendingReviews();
  }

  void _emitPendingReviews() {
    if (!_pendingController.isClosed) {
      _pendingController.add(pendingReviews);
    }
  }

  String _sentKeysKey(String userId) => 'windows_reminder_sent_$userId';
  String _pendingKey(String userId) => 'windows_pending_reviews_$userId';

  void _loadWindowsState(String userId) {
    final preferences = _preferences!;
    _sentKeys = (preferences.getStringList(_sentKeysKey(userId)) ?? []).toSet();
    final rawPending = preferences.getStringList(_pendingKey(userId)) ?? [];
    _pendingReviews = [];
    for (final raw in rawPending) {
      try {
        _pendingReviews.add(
            PendingReview.fromJson(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {
        // 忽略单条损坏记录，其余待复盘事项仍可恢复。
      }
    }
    _emitPendingReviews();
  }

  Future<void> _saveSentKeys() async {
    final userId = _windowsUserId;
    final preferences = _preferences;
    if (userId == null || preferences == null) return;
    final keys = _sentKeys.toList();
    if (keys.length > 1000) {
      keys.removeRange(0, keys.length - 1000);
      _sentKeys = keys.toSet();
    }
    await preferences.setStringList(_sentKeysKey(userId), keys);
  }

  Future<void> _savePendingReviews() async {
    final userId = _windowsUserId;
    final preferences = _preferences;
    if (userId == null || preferences == null) return;
    await preferences.setStringList(
      _pendingKey(userId),
      _pendingReviews.map((review) => jsonEncode(review.toJson())).toList(),
    );
  }

  /// 同步/编辑后重排未来提醒。
  Future<void> rescheduleAll(List<CalendarEvent> allEvents) async {
    if (Platform.isWindows) {
      await refreshWindows();
      return;
    }
    if (!Platform.isAndroid) return;
    await _plugin.cancelAll();
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 60));
    int count = 0;
    for (final event in allEvents) {
      if (event.isDeleted || event.reminderMinutes.isEmpty) continue;
      for (var i = 0; i < event.reminderMinutes.length; i++) {
        final minutes = event.reminderMinutes[i];
        final trigger =
            event.startAt.toLocal().subtract(Duration(minutes: minutes));
        if (trigger.isBefore(now) || trigger.isAfter(horizon)) continue;
        if (++count > 100) return;
        await _plugin.zonedSchedule(
          _notificationId(event.id, i, trigger),
          event.title,
          _bodyFor(event, minutes, ReminderKind.beforeStart),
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

  String _bodyFor(CalendarEvent event, int minutes, ReminderKind kind) {
    final time =
        '${event.localStart.hour.toString().padLeft(2, '0')}:${event.localStart.minute.toString().padLeft(2, '0')}';
    return switch (kind) {
      ReminderKind.atStart => '$time 开始',
      ReminderKind.ending => '距离结束还有 $minutes 分钟',
      ReminderKind.ended => '请确认本次日程是否完成',
      ReminderKind.beforeStart =>
        minutes == 0 ? '$time 开始' : '$minutes 分钟后（$time）开始',
    };
  }

  int _notificationId(String eventId, int reminderIndex, DateTime scheduledAt) {
    var hash = 0;
    final occurrenceKey = '$eventId:${scheduledAt.toUtc().toIso8601String()}';
    for (final code in occurrenceKey.codeUnits) {
      hash = 0x1fffffff & (hash * 31 + code);
    }
    return (hash * 8 + reminderIndex) & 0x7fffffff;
  }
}
