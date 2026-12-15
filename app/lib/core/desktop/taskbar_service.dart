import 'dart:io';

import 'package:flutter/services.dart';

class TaskbarService {
  static const _channel = MethodChannel('smart_calendar/taskbar');

  Future<void> update({
    required String tooltip,
    required double progress,
    required bool active,
    bool attention = false,
  }) async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('update', {
      'tooltip': tooltip,
      'progress': progress.clamp(0.0, 1.0),
      'state': attention
          ? 'error'
          : active
              ? 'normal'
              : 'none',
    });
  }

  Future<bool> isForegroundFullscreen() async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('isForegroundFullscreen') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> clear() async {
    if (!Platform.isWindows) return;
    await _channel.invokeMethod<void>('clear');
  }
}
