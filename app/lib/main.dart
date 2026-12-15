import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:window_manager/window_manager.dart';
import 'package:timezone/timezone.dart' as tz;

import 'app.dart';
import 'core/desktop/capsule_window.dart';
import 'core/providers.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows && args.length == 2 && args.first == '--capsule') {
    await runCapsuleWindow(int.parse(args[1]));
    return;
  }

  tzdata.initializeTimeZones();
  try {
    final timezoneName = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timezoneName));
  } catch (_) {
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
  }

  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    launchAtStartup.setup(
      appName: '智能日历',
      appPath: Platform.resolvedExecutable,
    );
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        minimumSize: Size(1000, 680),
        title: '智能日历',
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  final container = ProviderContainer();
  await container.read(localDbProvider).init();
  await container.read(reminderServiceProvider).init();

  runApp(UncontrolledProviderScope(
      container: container, child: const SmartCalendarApp()));
}
