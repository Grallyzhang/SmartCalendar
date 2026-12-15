import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_calendar/core/desktop/taskbar_service.dart';
import 'package:smart_calendar/core/notifications/reminder_service.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';

abstract final class WaterReminderScheduler {
  static List<DateTime> upcoming({
    required WindowsSettings settings,
    required DateTime? first,
    required DateTime now,
    Duration horizon = const Duration(days: 14),
  }) {
    if (!settings.waterEnabled) return const [];
    var candidate = first != null && first.isAfter(now)
        ? first
        : now.add(Duration(minutes: settings.waterIntervalMinutes));
    final end = now.add(horizon);
    final reminders = <DateTime>[];
    while (candidate.isBefore(end)) {
      if (settings.waterWorkdaysOnly && candidate.weekday > DateTime.friday) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + (DateTime.sunday - candidate.weekday + 1),
          settings.waterStartMinutes ~/ 60,
          settings.waterStartMinutes % 60,
        );
        continue;
      }
      final start = DateTime(
        candidate.year,
        candidate.month,
        candidate.day,
        settings.waterStartMinutes ~/ 60,
        settings.waterStartMinutes % 60,
      );
      final finish = DateTime(
        candidate.year,
        candidate.month,
        candidate.day,
        settings.waterEndMinutes ~/ 60,
        settings.waterEndMinutes % 60,
      );
      if (candidate.isBefore(start)) {
        candidate = start;
        continue;
      }
      if (!candidate.isBefore(finish)) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day + 1,
          settings.waterStartMinutes ~/ 60,
          settings.waterStartMinutes % 60,
        );
        continue;
      }
      if (candidate.isAfter(now)) reminders.add(candidate);
      candidate = candidate.add(
        Duration(minutes: settings.waterIntervalMinutes),
      );
    }
    return reminders;
  }
}

class WaterReminderService {
  WaterReminderService(this._reminders);

  final ReminderService _reminders;
  Timer? _timer;
  WindowsSettings _settings = const WindowsSettings();
  DateTime? _nextAt;
  final nextReminder = ValueNotifier<DateTime?>(null);

  Future<void> configure(WindowsSettings settings) async {
    final wasEnabled = _settings.waterEnabled;
    final intervalChanged =
        _settings.waterIntervalMinutes != settings.waterIntervalMinutes;
    _settings = settings;
    if (!settings.waterEnabled) {
      _timer?.cancel();
      _timer = null;
      _nextAt = null;
      nextReminder.value = null;
      await _reminders.rescheduleWaterReminders(const []);
      return;
    }
    if (_nextAt == null || !wasEnabled || intervalChanged) {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString('water_next_at');
      _nextAt = intervalChanged || saved == null
          ? DateTime.now().add(Duration(minutes: settings.waterIntervalMinutes))
          : DateTime.tryParse(saved);
      _nextAt ??=
          DateTime.now().add(Duration(minutes: settings.waterIntervalMinutes));
      await _saveNext();
    }
    if (Platform.isAndroid) {
      if (_nextAt == null || !_nextAt!.isAfter(DateTime.now())) {
        _nextAt = DateTime.now().add(
          Duration(minutes: settings.waterIntervalMinutes),
        );
        await _saveNext();
      }
      await _scheduleAndroid();
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 15), (_) => _tick());
    unawaited(_tick());
  }

  Future<void> drank() async {
    _nextAt =
        DateTime.now().add(Duration(minutes: _settings.waterIntervalMinutes));
    await _saveNext();
    await _scheduleAndroid();
  }

  Future<void> snooze() async {
    _nextAt = DateTime.now().add(const Duration(minutes: 10));
    await _saveNext();
    await _scheduleAndroid();
  }

  Future<void> stopToday() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _nextAt = tomorrow.add(Duration(minutes: _settings.waterStartMinutes));
    await _saveNext();
    await _scheduleAndroid();
  }

  Future<void> cancel() async {
    _timer?.cancel();
    _timer = null;
    _nextAt = null;
    nextReminder.value = null;
    await _saveNext();
    await _reminders.rescheduleWaterReminders(const []);
  }

  void sendTest() {
    _reminders.showWaterNotification(
      '喝水提醒',
      '测试通知：现在喝一点水，稍后再继续当前事项。',
    );
  }

  Future<void> _scheduleAndroid() async {
    if (!Platform.isAndroid) return;
    await _reminders.rescheduleWaterReminders(
      WaterReminderScheduler.upcoming(
        settings: _settings,
        first: _nextAt,
        now: DateTime.now(),
      ),
    );
  }

  Future<void> _tick() async {
    if (!_settings.waterEnabled) return;
    final now = DateTime.now();
    final minutes = now.hour * 60 + now.minute;
    final isWorkday = now.weekday <= DateTime.friday;
    if (_settings.waterWorkdaysOnly && !isWorkday) return;
    if (minutes < _settings.waterStartMinutes ||
        minutes >= _settings.waterEndMinutes) {
      if (_nextAt == null || _nextAt!.isBefore(now)) {
        var day = DateTime(now.year, now.month, now.day);
        if (minutes >= _settings.waterEndMinutes) {
          day = day.add(const Duration(days: 1));
        }
        _nextAt = day.add(Duration(minutes: _settings.waterStartMinutes));
        await _saveNext();
      }
      return;
    }
    final nextAt = _nextAt;
    if (nextAt == null || now.isBefore(nextAt)) return;
    final fullscreenDnd = _settings.fullscreenDoNotDisturb &&
        await TaskbarService().isForegroundFullscreen();
    if (!_settings.doNotDisturb && !fullscreenDnd) {
      _reminders.showWaterNotification(
        '该喝水了',
        '喝一点水，再继续当前事项。',
      );
    }
    _nextAt = now.add(Duration(minutes: _settings.waterIntervalMinutes));
    await _saveNext();
  }

  Future<void> _saveNext() async {
    nextReminder.value = _nextAt;
    final preferences = await SharedPreferences.getInstance();
    if (_nextAt == null) {
      await preferences.remove('water_next_at');
    } else {
      await preferences.setString('water_next_at', _nextAt!.toIso8601String());
    }
  }

  void dispose() {
    _timer?.cancel();
    nextReminder.dispose();
  }
}
