import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/config/app_config.dart';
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

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(user.displayName?.isNotEmpty == true ? user.displayName! : user.email),
            subtitle: Text(user.displayName?.isNotEmpty == true ? user.email : '点击设置昵称'),
            onTap: () => _editName(context, ref),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.public),
            title: const Text('时区'),
            trailing: DropdownButton<String>(
              value: user.timezone,
              underline: const SizedBox.shrink(),
              items: _timezones.map((tz) => DropdownMenuItem(value: tz, child: Text(tz))).toList(),
              onChanged: (tz) {
                if (tz != null) auth.updateProfile({'timezone': tz});
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('工作时间（AI 排程用）'),
            subtitle: Text('${_fmtMinutes(user.workdayStartMinutes)} - ${_fmtMinutes(user.workdayEndMinutes)}'),
            onTap: () => _editWorkday(context, ref),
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
            subtitle: const Text(AppConfig.apiBaseUrl),
          ),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('立即同步'),
            onTap: () => ref.read(calendarControllerProvider.notifier).sync(),
          ),
          const Divider(),
          ListTile(
            leading: Icon(Icons.logout, color: Theme.of(context).colorScheme.error),
            title: Text('退出登录', style: TextStyle(color: Theme.of(context).colorScheme.error)),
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
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      await ref.read(authControllerProvider.notifier).updateProfile({'displayName': name});
    }
  }

  Future<void> _editWorkday(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authControllerProvider).user!;
    final auth = ref.read(authControllerProvider.notifier);
    final start = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: user.workdayStartMinutes ~/ 60, minute: user.workdayStartMinutes % 60),
      helpText: '工作开始时间',
    );
    if (start == null || !context.mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: user.workdayEndMinutes ~/ 60, minute: user.workdayEndMinutes % 60),
      helpText: '工作结束时间',
    );
    if (end == null) return;
    final startMinutes = start.hour * 60 + start.minute;
    final endMinutes = end.hour * 60 + end.minute;
    if (startMinutes >= endMinutes) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('开始时间必须早于结束时间')));
      }
      return;
    }
    await auth.updateProfile({
      'workdayStartMinutes': startMinutes,
      'workdayEndMinutes': endMinutes,
    });
  }
}
