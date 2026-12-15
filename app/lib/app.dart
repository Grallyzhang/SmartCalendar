import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core/notifications/reminder_service.dart';
import 'core/providers.dart';
import 'core/settings/windows_settings.dart';
import 'core/theme/app_theme.dart';
import 'features/ai_chat/presentation/ai_chat_page.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/calendar/application/calendar_controller.dart';
import 'features/calendar/presentation/calendar_page.dart';
import 'features/quick_add/presentation/quick_add_dialog.dart';
import 'features/search/presentation/search_page.dart';
import 'features/settings/presentation/settings_page.dart';
import 'features/tasks/application/tasks_controller.dart';
import 'features/tasks/presentation/tasks_page.dart';
import 'features/today/application/pending_review_actions.dart';
import 'features/today/application/today_controller.dart';
import 'features/today/presentation/today_page.dart';

class SmartCalendarApp extends ConsumerWidget {
  const SmartCalendarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePreset = ref.watch(themeControllerProvider);
    return MaterialApp(
      title: '智能日历',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      locale: const Locale('zh', 'CN'),
      builder: (context, child) {
        if (!Platform.isWindows) return child ?? const SizedBox.shrink();
        return Column(
          children: [
            const _WindowsTitleBar(),
            Expanded(child: child ?? const SizedBox.shrink()),
          ],
        );
      },
      theme: AppTheme.data(themePreset),
      home: const _AuthGate(),
    );
  }
}

class _WindowsTitleBar extends StatefulWidget {
  const _WindowsTitleBar();

  @override
  State<_WindowsTitleBar> createState() => _WindowsTitleBarState();
}

class _WindowsTitleBarState extends State<_WindowsTitleBar>
    with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: SizedBox(
        height: 40,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Icon(
                      Icons.calendar_month_rounded,
                      size: 18,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 9),
                    Text(
                      '智能日历',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            WindowCaptionButton.minimize(
              brightness: theme.brightness,
              onPressed: () => unawaited(windowManager.minimize()),
            ),
            if (_isMaximized)
              WindowCaptionButton.unmaximize(
                brightness: theme.brightness,
                onPressed: () => unawaited(windowManager.unmaximize()),
              )
            else
              WindowCaptionButton.maximize(
                brightness: theme.brightness,
                onPressed: () => unawaited(windowManager.maximize()),
              ),
            WindowCaptionButton.close(
              brightness: theme.brightness,
              onPressed: () => unawaited(windowManager.close()),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthGate extends ConsumerWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth.restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return auth.isAuthed ? const MainShell() : const LoginPage();
  }
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WindowListener, TrayListener {
  int _index = 0;
  bool _exiting = false;
  bool _trayReady = false;
  String _trayStatus = '正在启动';

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      windowManager.addListener(this);
      trayManager.addListener(this);
    }
    final reminders = ref.read(reminderServiceProvider);
    reminders.onOpenApp = _openToday;
    reminders.onReviewAction = (review, action) =>
        ref.read(pendingReviewActionsProvider).handle(review, action);
    if (Platform.isWindows) {
      final capsule = ref.read(capsuleServiceProvider);
      capsule.onOpenApp = _openToday;
      capsule.onQuickAdd = (title) =>
          ref.read(tasksControllerProvider.notifier).saveTask(title: title);
      capsule.onToggleTask = (id) async {
        final tasks = ref.read(tasksControllerProvider).tasks;
        for (final task in tasks) {
          if (task.id == id) {
            await ref.read(tasksControllerProvider.notifier).toggleDone(task);
            return;
          }
        }
      };
      capsule.onHide = () => ref
          .read(windowsSettingsProvider.notifier)
          .update(capsuleEnabled: false);
      capsule.onSetPinned = (pinned) => ref
          .read(windowsSettingsProvider.notifier)
          .update(capsulePinned: pinned);
      capsule.onSetLocked = (locked) => ref
          .read(windowsSettingsProvider.notifier)
          .update(capsuleLocked: locked);
      unawaited(capsule.init());
      unawaited(ref.read(shortcutServiceProvider).register(
            onQuickAdd: _showQuickAdd,
            onSearch: _openSearch,
            onCapsule: () => capsule.toggleExpanded(),
          ));
    }
    unawaited(ref
        .read(waterReminderServiceProvider)
        .configure(ref.read(windowsSettingsProvider)));
    Future.microtask(() async {
      if (!mounted) return;
      final userId = ref.read(authControllerProvider).user?.id;
      if (userId != null) {
        await reminders.startWindowsLoop(userId);
      }
      if (!mounted) return;
      ref.read(calendarControllerProvider.notifier).sync();
      if (Platform.isWindows) {
        await windowManager.setPreventClose(true);
        await _setupTray();
        if (mounted) _updateDesktopStatus(ref.read(todayOverviewProvider));
      }
    });
  }

  @override
  void dispose() {
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    }
    final reminders = ref.read(reminderServiceProvider);
    reminders.onOpenApp = null;
    reminders.onReviewAction = null;
    reminders.stop();
    if (Platform.isWindows) {
      unawaited(ref.read(capsuleServiceProvider).close());
      unawaited(ref.read(shortcutServiceProvider).dispose());
    }
    ref.read(waterReminderServiceProvider).dispose();
    super.dispose();
  }

  Future<void> _setupTray() async {
    await trayManager.setIcon('assets/tray_icon.ico');
    await _updateTrayMenu();
    _trayReady = true;
  }

  Future<void> _updateTrayMenu() async {
    final settings = ref.read(windowsSettingsProvider);
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(label: _trayStatus, disabled: true),
      MenuItem.separator(),
      MenuItem(key: 'open', label: '打开主界面'),
      MenuItem(key: 'quick_add', label: '快速添加'),
      MenuItem(key: 'sync', label: '立即同步'),
      MenuItem.separator(),
      MenuItem.checkbox(
        key: 'capsule',
        label: '显示悬浮胶囊',
        checked: settings.capsuleEnabled,
      ),
      MenuItem.checkbox(
        key: 'dnd',
        label: '免打扰',
        checked: settings.doNotDisturb,
      ),
      MenuItem(key: 'settings', label: '设置'),
      MenuItem.separator(),
      MenuItem(key: 'exit', label: '退出智能日历'),
    ]));
  }

  Future<void> _showTrayMenu() async {
    if (!_trayReady || _exiting) return;
    await _updateTrayMenu();
    if (!_exiting) await trayManager.popUpContextMenu();
  }

  void _openToday() {
    if (!mounted || _exiting) return;
    if (_index != 0) setState(() => _index = 0);
    if (Platform.isWindows) {
      unawaited(windowManager.show().then((_) => windowManager.focus()));
      unawaited(ref.read(reminderServiceProvider).refreshWindows());
    }
  }

  void _showQuickAdd() {
    _openToday();
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      if (mounted) showGlobalQuickAdd(context);
    });
  }

  void _openSearch() {
    if (!mounted || _exiting) return;
    setState(() => _index = 1);
    if (Platform.isWindows) {
      unawaited(windowManager.show().then((_) => windowManager.focus()));
    }
  }

  void _openSettings() {
    if (!mounted || _exiting) return;
    if (_index != 5) setState(() => _index = 5);
    if (Platform.isWindows) {
      unawaited(windowManager.show().then((_) => windowManager.focus()));
    }
  }

  Future<void> _exitApp() async {
    if (_exiting) return;
    _exiting = true;
    ref.read(reminderServiceProvider).stop();
    await ref.read(taskbarServiceProvider).clear();
    await ref.read(capsuleServiceProvider).close();
    await ref.read(shortcutServiceProvider).dispose();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  Future<void> _updateDesktopStatus(TodayOverview overview) async {
    if (!Platform.isWindows || _exiting) return;
    final current = overview.currentEvent;
    final pendingCount =
        ref.read(reminderServiceProvider).pendingReviews.length;
    final remainingMinutes = overview.currentRemaining.isNegative
        ? 0
        : overview.currentRemaining.inMinutes;
    final nextEvent = overview.nextEvent;
    final tooltip = current != null
        ? '进行中：${current.title} · 剩余 ${_durationLabel(overview.currentRemaining)}${pendingCount > 0 ? ' · $pendingCount 项待复盘' : ''}'
        : pendingCount > 0
            ? '智能日历 · $pendingCount 项日程待复盘'
            : nextEvent != null
                ? '下一项：${nextEvent.title} · ${_nextEventLabel(overview)}'
                : '智能日历 · 当前空闲';
    _trayStatus = current != null
        ? '剩余 $remainingMinutes 分钟'
        : pendingCount > 0
            ? '$pendingCount 项待复盘'
            : nextEvent != null
                ? '下一项 ${nextEvent.localStart.hour.toString().padLeft(2, '0')}:${nextEvent.localStart.minute.toString().padLeft(2, '0')}'
                : '当前空闲';
    await ref.read(taskbarServiceProvider).update(
          tooltip: tooltip,
          progress: current != null
              ? overview.currentProgress
              : pendingCount > 0
                  ? 1
                  : 0,
          active: current != null,
          attention: pendingCount > 0,
        );
    if (_trayReady) {
      await trayManager.setToolTip(
          tooltip.length > 120 ? '${tooltip.substring(0, 119)}…' : tooltip);
    }
    await ref
        .read(capsuleServiceProvider)
        .update(overview, ref.read(windowsSettingsProvider));
  }

  @override
  void onWindowClose() async {
    if (_exiting) return;
    if (ref.read(windowsSettingsProvider).closeToTray) {
      await windowManager.hide();
    } else {
      await _exitApp();
    }
  }

  @override
  void onWindowRestore() {
    unawaited(ref.read(reminderServiceProvider).refreshWindows());
  }

  @override
  void onTrayIconMouseDown() => _openToday();

  @override
  void onTrayIconRightMouseDown() {
    unawaited(_showTrayMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        _openToday();
        break;
      case 'quick_add':
        _showQuickAdd();
        break;
      case 'sync':
        _openToday();
        unawaited(ref.read(calendarControllerProvider.notifier).sync());
        break;
      case 'capsule':
        final enabled = ref.read(windowsSettingsProvider).capsuleEnabled;
        unawaited(ref
            .read(windowsSettingsProvider.notifier)
            .update(capsuleEnabled: !enabled));
        break;
      case 'dnd':
        final enabled = ref.read(windowsSettingsProvider).doNotDisturb;
        unawaited(ref
            .read(windowsSettingsProvider.notifier)
            .update(doNotDisturb: !enabled));
        break;
      case 'settings':
        _openSettings();
        break;
      case 'exit':
        unawaited(_exitApp());
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TodayOverview>(todayOverviewProvider, (_, next) {
      unawaited(_updateDesktopStatus(next));
    });
    ref.listen<AsyncValue<List<PendingReview>>>(pendingReviewsProvider,
        (_, __) {
      unawaited(_updateDesktopStatus(ref.read(todayOverviewProvider)));
    });
    ref.listen<WindowsSettings>(windowsSettingsProvider, (previous, next) {
      if (previous?.beforeStartReminders != next.beforeStartReminders ||
          previous?.startReminders != next.startReminders ||
          previous?.endingReminders != next.endingReminders ||
          previous?.endingReminderMinutes != next.endingReminderMinutes ||
          previous?.endConfirmations != next.endConfirmations ||
          previous?.doNotDisturb != next.doNotDisturb) {
        unawaited(ref.read(reminderServiceProvider).refreshWindows());
      }
      unawaited(ref.read(waterReminderServiceProvider).configure(next));
      unawaited(_updateDesktopStatus(ref.read(todayOverviewProvider)));
    });
    return Platform.isWindows ? _buildWindows() : _buildMobile();
  }

  Widget _buildWindows() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final extended = constraints.maxWidth >= 1200;
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          body: Row(
            children: [
              NavigationRail(
                extended: extended,
                minExtendedWidth: 208,
                selectedIndex: _index,
                groupAlignment: -0.8,
                onDestinationSelected: (index) =>
                    setState(() => _index = index),
                leading: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child:
                            Icon(Icons.calendar_month, color: scheme.onPrimary),
                      ),
                      if (extended) ...[
                        const SizedBox(width: 12),
                        Text(
                          '智能日历',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ],
                    ],
                  ),
                ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.wb_sunny_outlined),
                    selectedIcon: Icon(Icons.wb_sunny),
                    label: Text('今天'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.search_outlined),
                    selectedIcon: Icon(Icons.search),
                    label: Text('搜索'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.calendar_month_outlined),
                    selectedIcon: Icon(Icons.calendar_month),
                    label: Text('日历'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.check_circle_outline),
                    selectedIcon: Icon(Icons.check_circle),
                    label: Text('任务'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.smart_toy_outlined),
                    label: Text('AI 助手'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: Text('设置'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: IndexedStack(
                  index: _index,
                  children: const [
                    TodayPage(),
                    SearchPage(),
                    CalendarPage(),
                    TasksPage(),
                    AiChatPage(),
                    SettingsPage(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobile() {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          TodayPage(),
          SearchPage(),
          CalendarPage(),
          TasksPage(),
          AiChatPage(),
          SettingsPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.wb_sunny_outlined),
              selectedIcon: Icon(Icons.wb_sunny),
              label: '今天'),
          NavigationDestination(
              icon: Icon(Icons.search_outlined),
              selectedIcon: Icon(Icons.search),
              label: '搜索'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: '日历'),
          NavigationDestination(
              icon: Icon(Icons.check_circle_outline),
              selectedIcon: Icon(Icons.check_circle),
              label: '任务'),
          NavigationDestination(
              icon: Icon(Icons.smart_toy_outlined), label: 'AI 助手'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: '设置'),
        ],
      ),
    );
  }
}

String _durationLabel(Duration duration) {
  if (duration.isNegative) return '0 分钟';
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  if (hours == 0) return '${duration.inMinutes} 分钟';
  if (minutes == 0) return '$hours 小时';
  return '$hours 小时 $minutes 分钟';
}

String _nextEventLabel(TodayOverview overview) {
  final duration = overview.nextEvent!.localStart.difference(overview.now);
  if (duration.inMinutes < 1) return '即将开始';
  return '${_durationLabel(duration)}后开始';
}
