import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/utils/quick_add_parser.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

Future<void> showGlobalQuickAdd(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const Dialog(
      child: SizedBox(width: 560, child: QuickAddDialog()),
    ),
  );
}

class QuickAddDialog extends ConsumerStatefulWidget {
  const QuickAddDialog({super.key});

  @override
  ConsumerState<QuickAddDialog> createState() => _QuickAddDialogState();
}

class _QuickAddDialogState extends ConsumerState<QuickAddDialog> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final result = parseQuickAdd(_controller.text);
    if (result.title.isEmpty || _saving) return;
    setState(() => _saving = true);
    final ok = result.isEvent
        ? await ref.read(calendarControllerProvider.notifier).saveEvent(
              title: result.title,
              startLocal: result.startLocal!,
              endLocal: result.endLocal!,
              isAllDay: false,
            )
        : await ref
            .read(tasksControllerProvider.notifier)
            .saveTask(title: result.title);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.isEvent ? '日程已创建' : '任务已添加到收集箱')));
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = parseQuickAdd(_controller.text);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('快速添加', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          const Text('Ctrl + Shift + A 可随时打开；无时间内容保存为收集箱任务。'),
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              hintText: '明天下午 3 点写周报 1 小时',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.bolt_outlined),
            ),
          ),
          const SizedBox(height: 12),
          if (_controller.text.trim().isNotEmpty)
            Text(
              result.isEvent
                  ? '${result.title} · ${DateFormat('M月d日 HH:mm').format(result.startLocal!)}–${DateFormat('HH:mm').format(result.endLocal!)}'
                  : '收集箱任务 · ${result.title}',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消')),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add),
                label: Text(result.isEvent ? '创建日程' : '添加任务'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
