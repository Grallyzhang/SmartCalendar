import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/config/app_config.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';
import 'package:smart_calendar/core/theme/app_theme.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/settings/presentation/ai_config_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const _timezones = [
    'Asia/Shanghai',
    'Asia/Tokyo',
    'Asia/Singapore',
    'Europe/London',
    'Europe/Paris',
    'America/New_York',
    'America/Los_Angeles',
    'UTC',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const SizedBox.shrink();
    final auth = ref.read(authControllerProvider.notifier);
    final themePreset = ref.watch(themeControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(user.displayName?.isNotEmpty == true
                    ? user.displayName!
                    : user.email),
                subtitle: Text(user.displayName?.isNotEmpty == true
                    ? user.email
                    : '点击设置昵称'),
                onTap: () => _editName(context, ref),
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('外观主题', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      '选择主界面的背景与对比度',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<AppThemePreset>(
                        showSelectedIcon: false,
                        segments: AppThemePreset.values
                            .map(
                              (preset) => ButtonSegment(
                                value: preset,
                                icon: Icon(preset.icon),
                                label: Text(preset.label),
                              ),
                            )
                            .toList(),
                        selected: {themePreset},
                        onSelectionChanged: (selection) => ref
                            .read(themeControllerProvider.notifier)
                            .setPreset(selection.first),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              if (Platform.isWindows) ...[
                const _WindowsReminderSettings(),
                const Divider(),
              ] else ...[
                const _WaterReminderSettings(),
                const Divider(),
              ],
              ListTile(
                leading: const Icon(Icons.public),
                title: const Text('时区'),
                trailing: DropdownButton<String>(
                  value: user.timezone,
                  underline: const SizedBox.shrink(),
                  items: _timezones
                      .map((tz) => DropdownMenuItem(value: tz, child: Text(tz)))
                      .toList(),
                  onChanged: (tz) {
                    if (tz != null) auth.updateProfile({'timezone': tz});
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('工作时间（AI 排程用）'),
                subtitle: Text(
                    '${_fmtMinutes(user.workdayStartMinutes)} - ${_fmtMinutes(user.workdayEndMinutes)}'),
                onTap: () => _editWorkday(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: const Text('自动每日回顾时间'),
                subtitle: Text(
                    '${_fmtMinutes(user.dailyReviewTimeMinutes)} · 云端定时生成，离线时本地兜底'),
                onTap: () => _editReviewTime(context, ref),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.auto_fix_high_outlined),
                title: const Text('允许 AI 自动调整'),
                subtitle: const Text('默认仅生成建议；开启后仍可撤销每次调整'),
                value: user.aiAutoAdjust,
                onChanged: (value) =>
                    auth.updateProfile({'aiAutoAdjust': value}),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.smart_toy_outlined),
                title: const Text('大模型'),
                subtitle: const Text('Base URL、API Key、模型（随账号保存）'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AiConfigPage()),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('服务器'),
                subtitle: Text(AppConfig.apiBaseUrl),
              ),
              ListTile(
                leading: const Icon(Icons.sync),
                title: const Text('立即同步'),
                onTap: () =>
                    ref.read(calendarControllerProvider.notifier).sync(),
              ),
              if (Platform.isWindows) ...[
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('导出完整 JSON 备份'),
                  subtitle: const Text('日程、任务、清单、标签、回顾和必要偏好，不含令牌或密钥'),
                  onTap: () => _exportJson(context, ref),
                ),
                ListTile(
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: const Text('导出 ICS 日历'),
                  subtitle: const Text('保留日程时间与重复规则，便于迁移到其他日历'),
                  onTap: () => _exportIcs(context, ref),
                ),
              ],
              const Divider(),
              ListTile(
                leading: Icon(Icons.logout,
                    color: Theme.of(context).colorScheme.error),
                title: Text('退出登录',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
                onTap: () => auth.logout(),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '大模型配置按账号保存，API Key 加密存储在服务端，不会回显完整内容。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmtMinutes(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> _editName(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authControllerProvider).user!;
    final controller = TextEditingController(text: user.displayName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('设置昵称'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await ref
          .read(authControllerProvider.notifier)
          .updateProfile({'displayName': name});
    }
  }

  Future<void> _exportJson(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(authControllerProvider).user!.id;
    final path = await ref
        .read(exportServiceProvider)
        .exportJson(userId, ref.read(windowsSettingsProvider));
    if (path != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('JSON 备份已保存：$path')));
    }
  }

  Future<void> _exportIcs(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(authControllerProvider).user!.id;
    final path = await ref.read(exportServiceProvider).exportIcs(userId);
    if (path != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('ICS 日历已保存：$path')));
    }
  }

  Future<void> _editReviewTime(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authControllerProvider).user!;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: user.dailyReviewTimeMinutes ~/ 60,
          minute: user.dailyReviewTimeMinutes % 60),
      helpText: '每日回顾生成时间',
    );
    if (time == null) return;
    await ref.read(authControllerProvider.notifier).updateProfile(
        {'dailyReviewTimeMinutes': time.hour * 60 + time.minute});
  }

  Future<void> _editWorkday(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authControllerProvider).user!;
    final auth = ref.read(authControllerProvider.notifier);
    final start = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: user.workdayStartMinutes ~/ 60,
          minute: user.workdayStartMinutes % 60),
      helpText: '工作开始时间',
    );
    if (start == null || !context.mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: user.workdayEndMinutes ~/ 60,
          minute: user.workdayEndMinutes % 60),
      helpText: '工作结束时间',
    );
    if (end == null) return;
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes = end.hour * 60 + end.minute;
    if (startMinutes >= endMinutes) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('开始时间必须早于结束时间')));
      }
      return;
    }
    await auth.updateProfile({
      'workdayStartMinutes': startMinutes,
      'workdayEndMinutes': endMinutes,
    });
  }
}

class _WindowsReminderSettings extends ConsumerWidget {
  const _WindowsReminderSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(windowsSettingsProvider);
    final controller = ref.read(windowsSettingsProvider.notifier);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child:
                Text('提醒与后台运行', style: Theme.of(context).textTheme.titleSmall),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_outlined),
          title: const Text('日程开始前提醒'),
          subtitle: const Text('按每条日程设置的提前量提醒'),
          value: settings.beforeStartReminders,
          onChanged: (value) => controller.update(beforeStartReminders: value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.play_arrow_outlined),
          title: const Text('日程开始时提醒'),
          subtitle: const Text('到达开始时间时提醒一次'),
          value: settings.startReminders,
          onChanged: (value) => controller.update(startReminders: value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.timer_outlined),
          title: const Text('结束前提醒'),
          subtitle: Text(settings.endingReminders
              ? '提前 ${settings.endingReminderMinutes} 分钟，仅提示即将结束'
              : '默认关闭，进行中不反复打断'),
          value: settings.endingReminders,
          onChanged: (value) => controller.update(endingReminders: value),
        ),
        if (settings.endingReminders)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 24, 12),
            child: Row(
              children: [
                const Text('提前量'),
                const Spacer(),
                DropdownButton<int>(
                  value: settings.endingReminderMinutes,
                  underline: const SizedBox.shrink(),
                  items: const [5, 10]
                      .map((minutes) => DropdownMenuItem(
                          value: minutes, child: Text('$minutes 分钟')))
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      controller.update(endingReminderMinutes: value);
                    }
                  },
                ),
              ],
            ),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.fact_check_outlined),
          title: const Text('结束确认与待复盘'),
          subtitle: const Text('结束时只确认一次，未响应不会自动完成'),
          value: settings.endConfirmations,
          onChanged: (value) => controller.update(endConfirmations: value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.power_settings_new),
          title: const Text('开机启动'),
          subtitle: const Text('登录 Windows 后启动智能日历'),
          value: settings.launchAtStartup,
          onChanged: (value) async {
            final ok = await controller.setLaunchAtStartup(value);
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('开机启动设置失败，请稍后重试')),
              );
            }
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.close_fullscreen),
          title: const Text('关闭按钮最小化到托盘'),
          subtitle: const Text('保持提醒运行；退出应用后不再提醒'),
          value: settings.closeToTray,
          onChanged: (value) => controller.update(closeToTray: value),
        ),
        const Divider(),
        SwitchListTile(
          secondary: const Icon(Icons.picture_in_picture_alt_outlined),
          title: const Text('悬浮胶囊'),
          subtitle: const Text('独立置顶窗口；Hover 展开今天事项，支持拖动与多屏位置记忆'),
          value: settings.capsuleEnabled,
          onChanged: (value) => controller.update(capsuleEnabled: value),
        ),
        if (settings.capsuleEnabled) ...[
          SwitchListTile(
            secondary: const Icon(Icons.push_pin_outlined),
            title: const Text('固定展开胶囊'),
            value: settings.capsulePinned,
            onChanged: (value) => controller.update(capsulePinned: value),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('锁定胶囊位置'),
            value: settings.capsuleLocked,
            onChanged: (value) => controller.update(capsuleLocked: value),
          ),
          ListTile(
            leading: const Icon(Icons.opacity),
            title: const Text('胶囊不透明度'),
            subtitle: Slider(
              value: settings.capsuleOpacity,
              min: 0.55,
              max: 1,
              divisions: 9,
              label: '${(settings.capsuleOpacity * 100).round()}%',
              onChanged: (value) => controller.update(capsuleOpacity: value),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('胶囊进度色'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: settings.capsuleColor,
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(
                        value: 'traffic', child: Text('绿 → 黄 → 红')),
                    const DropdownMenuItem(
                        value: 'blue', child: Text('蓝 → 紫 → 红')),
                    const DropdownMenuItem(
                        value: 'single', child: Text('单色强调色')),
                    if (settings.capsuleColor.startsWith('#'))
                      DropdownMenuItem(
                          value: settings.capsuleColor,
                          child: Text(settings.capsuleColor)),
                  ],
                  onChanged: (value) {
                    if (value != null) controller.update(capsuleColor: value);
                  },
                ),
                IconButton(
                  tooltip: '自定义十六进制颜色',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _editCapsuleColor(context, ref),
                ),
              ],
            ),
          ),
        ],
        SwitchListTile(
          secondary: const Icon(Icons.do_not_disturb_on_outlined),
          title: const Text('免打扰'),
          subtitle: const Text('隐藏胶囊并暂停应用额外通知，结束后不补发'),
          value: settings.doNotDisturb,
          onChanged: (value) => controller.update(doNotDisturb: value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fullscreen_outlined),
          title: const Text('全屏应用时自动免打扰'),
          subtitle: const Text('游戏、视频或演示全屏时隐藏胶囊并暂停额外提醒'),
          value: settings.fullscreenDoNotDisturb,
          onChanged: (value) =>
              controller.update(fullscreenDoNotDisturb: value),
        ),
        const Divider(),
        const _WaterReminderSettings(),
      ],
    );
  }

  Future<void> _editCapsuleColor(BuildContext context, WidgetRef ref) async {
    final current = ref.read(windowsSettingsProvider).capsuleColor;
    final input = TextEditingController(
        text: current.startsWith('#') ? current : '#8B9DFF');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('自定义胶囊进度色'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: 7,
          decoration:
              const InputDecoration(labelText: '十六进制颜色', hintText: '#8B9DFF'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(context, input.text.trim().toUpperCase()),
              child: const Text('保存')),
        ],
      ),
    );
    input.dispose();
    if (value == null || !context.mounted) return;
    if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(value)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入 #RRGGBB 格式的颜色')));
      return;
    }
    await ref
        .read(windowsSettingsProvider.notifier)
        .update(capsuleColor: value);
  }
}

class _WaterReminderSettings extends ConsumerWidget {
  const _WaterReminderSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(windowsSettingsProvider);
    final controller = ref.read(windowsSettingsProvider.notifier);
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.water_drop_outlined),
          title: const Text('喝水提醒'),
          subtitle: Text(settings.waterEnabled
              ? '每 ${settings.waterIntervalMinutes} 分钟 · ${_fmtMinutes(settings.waterStartMinutes)}–${_fmtMinutes(settings.waterEndMinutes)}'
              : '默认关闭，与日程提醒独立'),
          value: settings.waterEnabled,
          onChanged: (value) => controller.update(waterEnabled: value),
        ),
        if (settings.waterEnabled) ...[
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('提醒间隔'),
            trailing: DropdownButton<int>(
              value: settings.waterIntervalMinutes,
              underline: const SizedBox.shrink(),
              items: const [45, 60, 90, 120]
                  .map((minutes) => DropdownMenuItem(
                      value: minutes, child: Text('$minutes 分钟')))
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  controller.update(waterIntervalMinutes: value);
                }
              },
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.work_outline),
            title: const Text('仅工作日'),
            value: settings.waterWorkdaysOnly,
            onChanged: (value) => controller.update(waterWorkdaysOnly: value),
          ),
          ListTile(
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('生效时段'),
            subtitle: Text(
                '${_fmtMinutes(settings.waterStartMinutes)}–${_fmtMinutes(settings.waterEndMinutes)}'),
            onTap: () => _editWaterPeriod(context, ref),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                    onPressed: ref.read(waterReminderServiceProvider).drank,
                    child: const Text('已喝水')),
                OutlinedButton(
                    onPressed: ref.read(waterReminderServiceProvider).snooze,
                    child: const Text('10 分钟后')),
                OutlinedButton(
                    onPressed: ref.read(waterReminderServiceProvider).stopToday,
                    child: const Text('今天不再提醒')),
                TextButton(
                    onPressed: ref.read(waterReminderServiceProvider).sendTest,
                    child: const Text('发送测试通知')),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _fmtMinutes(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> _editWaterPeriod(BuildContext context, WidgetRef ref) async {
    final settings = ref.read(windowsSettingsProvider);
    final start = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: settings.waterStartMinutes ~/ 60,
          minute: settings.waterStartMinutes % 60),
      helpText: '喝水提醒开始时间',
    );
    if (start == null || !context.mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: settings.waterEndMinutes ~/ 60,
          minute: settings.waterEndMinutes % 60),
      helpText: '喝水提醒结束时间',
    );
    if (end == null) return;
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes = end.hour * 60 + end.minute;
    if (startMinutes >= endMinutes) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('开始时间必须早于结束时间')));
      }
      return;
    }
    await ref
        .read(windowsSettingsProvider.notifier)
        .update(waterStartMinutes: startMinutes, waterEndMinutes: endMinutes);
  }
}
