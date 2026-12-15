import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WindowsSettings {
  static const beforeStartKey = 'windows_before_start_reminders';
  static const startKey = 'windows_start_reminders';
  static const endingKey = 'windows_ending_reminders';
  static const endingMinutesKey = 'windows_ending_reminder_minutes';
  static const confirmationKey = 'windows_end_confirmations';
  static const startupKey = 'windows_launch_at_startup';
  static const closeToTrayKey = 'windows_close_to_tray';
  static const capsuleEnabledKey = 'windows_capsule_enabled';
  static const capsulePinnedKey = 'windows_capsule_pinned';
  static const capsuleLockedKey = 'windows_capsule_locked';
  static const capsuleOpacityKey = 'windows_capsule_opacity';
  static const capsuleColorKey = 'windows_capsule_color';
  static const doNotDisturbKey = 'windows_do_not_disturb';
  static const fullscreenDoNotDisturbKey = 'windows_fullscreen_dnd';
  static const waterEnabledKey = 'windows_water_enabled';
  static const waterIntervalKey = 'windows_water_interval';
  static const waterStartKey = 'windows_water_start';
  static const waterEndKey = 'windows_water_end';
  static const waterWorkdaysKey = 'windows_water_workdays';

  final bool beforeStartReminders;
  final bool startReminders;
  final bool endingReminders;
  final int endingReminderMinutes;
  final bool endConfirmations;
  final bool launchAtStartup;
  final bool closeToTray;
  final bool capsuleEnabled;
  final bool capsulePinned;
  final bool capsuleLocked;
  final double capsuleOpacity;
  final String capsuleColor;
  final bool doNotDisturb;
  final bool fullscreenDoNotDisturb;
  final bool waterEnabled;
  final int waterIntervalMinutes;
  final int waterStartMinutes;
  final int waterEndMinutes;
  final bool waterWorkdaysOnly;

  const WindowsSettings({
    this.beforeStartReminders = true,
    this.startReminders = true,
    this.endingReminders = false,
    this.endingReminderMinutes = 5,
    this.endConfirmations = true,
    this.launchAtStartup = false,
    this.closeToTray = true,
    this.capsuleEnabled = true,
    this.capsulePinned = false,
    this.capsuleLocked = false,
    this.capsuleOpacity = 0.96,
    this.capsuleColor = 'traffic',
    this.doNotDisturb = false,
    this.fullscreenDoNotDisturb = true,
    this.waterEnabled = false,
    this.waterIntervalMinutes = 60,
    this.waterStartMinutes = 540,
    this.waterEndMinutes = 1320,
    this.waterWorkdaysOnly = false,
  });

  factory WindowsSettings.fromPreferences(SharedPreferences preferences) {
    return WindowsSettings(
      beforeStartReminders: preferences.getBool(beforeStartKey) ?? true,
      startReminders: preferences.getBool(startKey) ?? true,
      endingReminders: preferences.getBool(endingKey) ?? false,
      endingReminderMinutes: preferences.getInt(endingMinutesKey) ?? 5,
      endConfirmations: preferences.getBool(confirmationKey) ?? true,
      launchAtStartup: preferences.getBool(startupKey) ?? false,
      closeToTray: preferences.getBool(closeToTrayKey) ?? true,
      capsuleEnabled: preferences.getBool(capsuleEnabledKey) ?? true,
      capsulePinned: preferences.getBool(capsulePinnedKey) ?? false,
      capsuleLocked: preferences.getBool(capsuleLockedKey) ?? false,
      capsuleOpacity: preferences.getDouble(capsuleOpacityKey) ?? 0.96,
      capsuleColor: preferences.getString(capsuleColorKey) ?? 'traffic',
      doNotDisturb: preferences.getBool(doNotDisturbKey) ?? false,
      fullscreenDoNotDisturb:
          preferences.getBool(fullscreenDoNotDisturbKey) ?? true,
      waterEnabled: preferences.getBool(waterEnabledKey) ?? false,
      waterIntervalMinutes: preferences.getInt(waterIntervalKey) ?? 60,
      waterStartMinutes: preferences.getInt(waterStartKey) ?? 540,
      waterEndMinutes: preferences.getInt(waterEndKey) ?? 1320,
      waterWorkdaysOnly: preferences.getBool(waterWorkdaysKey) ?? false,
    );
  }

  WindowsSettings copyWith({
    bool? beforeStartReminders,
    bool? startReminders,
    bool? endingReminders,
    int? endingReminderMinutes,
    bool? endConfirmations,
    bool? launchAtStartup,
    bool? closeToTray,
    bool? capsuleEnabled,
    bool? capsulePinned,
    bool? capsuleLocked,
    double? capsuleOpacity,
    String? capsuleColor,
    bool? doNotDisturb,
    bool? fullscreenDoNotDisturb,
    bool? waterEnabled,
    int? waterIntervalMinutes,
    int? waterStartMinutes,
    int? waterEndMinutes,
    bool? waterWorkdaysOnly,
  }) {
    return WindowsSettings(
      beforeStartReminders: beforeStartReminders ?? this.beforeStartReminders,
      startReminders: startReminders ?? this.startReminders,
      endingReminders: endingReminders ?? this.endingReminders,
      endingReminderMinutes:
          endingReminderMinutes ?? this.endingReminderMinutes,
      endConfirmations: endConfirmations ?? this.endConfirmations,
      launchAtStartup: launchAtStartup ?? this.launchAtStartup,
      closeToTray: closeToTray ?? this.closeToTray,
      capsuleEnabled: capsuleEnabled ?? this.capsuleEnabled,
      capsulePinned: capsulePinned ?? this.capsulePinned,
      capsuleLocked: capsuleLocked ?? this.capsuleLocked,
      capsuleOpacity: capsuleOpacity ?? this.capsuleOpacity,
      capsuleColor: capsuleColor ?? this.capsuleColor,
      doNotDisturb: doNotDisturb ?? this.doNotDisturb,
      fullscreenDoNotDisturb:
          fullscreenDoNotDisturb ?? this.fullscreenDoNotDisturb,
      waterEnabled: waterEnabled ?? this.waterEnabled,
      waterIntervalMinutes: waterIntervalMinutes ?? this.waterIntervalMinutes,
      waterStartMinutes: waterStartMinutes ?? this.waterStartMinutes,
      waterEndMinutes: waterEndMinutes ?? this.waterEndMinutes,
      waterWorkdaysOnly: waterWorkdaysOnly ?? this.waterWorkdaysOnly,
    );
  }
}

final windowsSettingsProvider =
    NotifierProvider<WindowsSettingsController, WindowsSettings>(
  WindowsSettingsController.new,
);

class WindowsSettingsController extends Notifier<WindowsSettings> {
  @override
  WindowsSettings build() {
    Future.microtask(_restore);
    return const WindowsSettings();
  }

  Future<void> _restore() async {
    final preferences = await SharedPreferences.getInstance();
    state = WindowsSettings.fromPreferences(preferences);
  }

  Future<void> update({
    bool? beforeStartReminders,
    bool? startReminders,
    bool? endingReminders,
    int? endingReminderMinutes,
    bool? endConfirmations,
    bool? closeToTray,
    bool? capsuleEnabled,
    bool? capsulePinned,
    bool? capsuleLocked,
    double? capsuleOpacity,
    String? capsuleColor,
    bool? doNotDisturb,
    bool? fullscreenDoNotDisturb,
    bool? waterEnabled,
    int? waterIntervalMinutes,
    int? waterStartMinutes,
    int? waterEndMinutes,
    bool? waterWorkdaysOnly,
  }) async {
    final next = state.copyWith(
      beforeStartReminders: beforeStartReminders,
      startReminders: startReminders,
      endingReminders: endingReminders,
      endingReminderMinutes: endingReminderMinutes,
      endConfirmations: endConfirmations,
      closeToTray: closeToTray,
      capsuleEnabled: capsuleEnabled,
      capsulePinned: capsulePinned,
      capsuleLocked: capsuleLocked,
      capsuleOpacity: capsuleOpacity,
      capsuleColor: capsuleColor,
      doNotDisturb: doNotDisturb,
      fullscreenDoNotDisturb: fullscreenDoNotDisturb,
      waterEnabled: waterEnabled,
      waterIntervalMinutes: waterIntervalMinutes,
      waterStartMinutes: waterStartMinutes,
      waterEndMinutes: waterEndMinutes,
      waterWorkdaysOnly: waterWorkdaysOnly,
    );
    state = next;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(
        WindowsSettings.beforeStartKey, next.beforeStartReminders);
    await preferences.setBool(WindowsSettings.startKey, next.startReminders);
    await preferences.setBool(WindowsSettings.endingKey, next.endingReminders);
    await preferences.setInt(
        WindowsSettings.endingMinutesKey, next.endingReminderMinutes);
    await preferences.setBool(
        WindowsSettings.confirmationKey, next.endConfirmations);
    await preferences.setBool(WindowsSettings.closeToTrayKey, next.closeToTray);
    await preferences.setBool(
        WindowsSettings.capsuleEnabledKey, next.capsuleEnabled);
    await preferences.setBool(
        WindowsSettings.capsulePinnedKey, next.capsulePinned);
    await preferences.setBool(
        WindowsSettings.capsuleLockedKey, next.capsuleLocked);
    await preferences.setDouble(
        WindowsSettings.capsuleOpacityKey, next.capsuleOpacity);
    await preferences.setString(
        WindowsSettings.capsuleColorKey, next.capsuleColor);
    await preferences.setBool(
        WindowsSettings.doNotDisturbKey, next.doNotDisturb);
    await preferences.setBool(
        WindowsSettings.fullscreenDoNotDisturbKey, next.fullscreenDoNotDisturb);
    await preferences.setBool(
        WindowsSettings.waterEnabledKey, next.waterEnabled);
    await preferences.setInt(
        WindowsSettings.waterIntervalKey, next.waterIntervalMinutes);
    await preferences.setInt(
        WindowsSettings.waterStartKey, next.waterStartMinutes);
    await preferences.setInt(WindowsSettings.waterEndKey, next.waterEndMinutes);
    await preferences.setBool(
        WindowsSettings.waterWorkdaysKey, next.waterWorkdaysOnly);
  }

  Future<bool> setLaunchAtStartup(bool enabled) async {
    if (!Platform.isWindows) return false;
    final succeeded = enabled
        ? await launchAtStartup.enable()
        : await launchAtStartup.disable();
    if (!succeeded) return false;
    state = state.copyWith(launchAtStartup: enabled);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(WindowsSettings.startupKey, enabled);
    return true;
  }
}
