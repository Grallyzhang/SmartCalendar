import 'dart:async';
import 'dart:io';

import 'package:smart_calendar/core/desktop/capsule_ipc.dart';
import 'package:smart_calendar/core/desktop/taskbar_service.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';
import 'package:smart_calendar/features/today/application/today_controller.dart';

class CapsuleService {
  Process? _process;
  CapsuleIpcPeer? _peer;
  Future<CapsuleIpcPeer>? _creating;
  Map<String, dynamic>? _lastPayload;
  bool _delivering = false;
  bool _initialized = false;

  Future<bool> Function(String title)? onQuickAdd;
  Future<void> Function(String id)? onToggleTask;
  void Function()? onOpenApp;
  Future<void> Function()? onHide;
  Future<void> Function(bool pinned)? onSetPinned;
  Future<void> Function(bool locked)? onSetLocked;
  Future<void> Function(bool expanded)? onExpanded;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
  }

  Future<dynamic> _handleMethod(String method, dynamic arguments) async {
    switch (method) {
      case 'quickAdd':
        return await onQuickAdd?.call(arguments as String) ?? false;
      case 'toggleTask':
        await onToggleTask?.call(arguments as String);
        return true;
      case 'openApp':
        onOpenApp?.call();
        return true;
      case 'hide':
        await onHide?.call();
        return true;
      case 'setPinned':
        await onSetPinned?.call(arguments as bool);
        return true;
      case 'setLocked':
        await onSetLocked?.call(arguments as bool);
        return true;
      case 'expanded':
        await onExpanded?.call(arguments as bool);
        return true;
      default:
        return null;
    }
  }

  Future<void> update(TodayOverview overview, WindowsSettings settings) async {
    await init();
    _lastPayload = {
      'snapshot': _snapshot(overview),
      'settings': {
        'pinned': settings.capsulePinned,
        'locked': settings.capsuleLocked,
        'opacity': settings.capsuleOpacity,
        'color': settings.capsuleColor,
      },
    };
    final fullscreenDnd = settings.fullscreenDoNotDisturb &&
        await TaskbarService().isForegroundFullscreen();
    if (!settings.capsuleEnabled || settings.doNotDisturb || fullscreenDnd) {
      final peer = _peer;
      if (peer != null) {
        try {
          await peer.invoke('hide');
        } catch (_) {}
      }
      return;
    }
    final peer = await _ensurePeer();
    await peer.invoke('show');
    await _deliverWhenReady();
  }

  Future<void> toggleExpanded() async {
    final peer = _peer;
    if (peer == null) return;
    try {
      await peer.invoke('toggleExpanded');
    } catch (_) {}
  }

  Future<void> close() async {
    final peer = _peer;
    final process = _process;
    _peer = null;
    _process = null;
    if (peer != null) {
      try {
        await peer.invoke('window_close');
      } catch (_) {
        process?.kill();
      }
      await peer.close();
    } else {
      process?.kill();
    }
  }

  Future<CapsuleIpcPeer> _ensurePeer() async {
    final existing = _peer;
    if (existing != null) return existing;
    final creating = _creating;
    if (creating != null) return creating;
    final creation = _createPeer();
    _creating = creation;
    try {
      return await creation;
    } finally {
      _creating = null;
    }
  }

  Future<CapsuleIpcPeer> _createPeer() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    Process? process;
    try {
      process = await Process.start(
        Platform.resolvedExecutable,
        ['--capsule', '${server.port}'],
        workingDirectory: File(Platform.resolvedExecutable).parent.path,
      );
      _process = process;
      final socket = await server.first.timeout(const Duration(seconds: 10));
      final peer = CapsuleIpcPeer(socket)..onMethod = _handleMethod;
      peer.onClosed = () {
        if (identical(_peer, peer)) {
          _peer = null;
          _process = null;
        }
      };
      peer.listen();
      _peer = peer;
      return peer;
    } catch (_) {
      process?.kill();
      rethrow;
    } finally {
      await server.close();
    }
  }

  Future<void> _deliverWhenReady() async {
    if (_delivering) return;
    _delivering = true;
    try {
      for (var attempt = 0; attempt < 20; attempt++) {
        final payload = _lastPayload;
        final peer = _peer;
        if (payload == null || peer == null) return;
        try {
          await peer.invoke('update', payload);
          return;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    } finally {
      _delivering = false;
    }
  }

  Map<String, dynamic> _snapshot(TodayOverview overview) {
    final current = overview.currentEvent;
    final next = overview.nextEvent;
    return {
      'now': overview.now.toIso8601String(),
      'current': current == null
          ? null
          : {
              'id': current.id,
              'title': current.title,
              'taskId': overview.currentTask?.id,
              'taskDone': overview.currentTask?.isDone ?? false,
              'remainingMinutes': overview.currentRemaining.inMinutes,
              'progress': overview.currentProgress,
            },
      'next': next == null
          ? null
          : {
              'id': next.id,
              'title': next.title,
              'startAt': next.localStart.toIso8601String(),
            },
      'tasks': [...overview.dueTasks, ...overview.unscheduledTasks]
          .take(8)
          .map((task) => {'id': task.id, 'title': task.title})
          .toList(),
    };
  }
}
