import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';
import 'package:smart_calendar/features/today/application/today_controller.dart';
import 'package:smart_calendar/features/today/application/today_logs_controller.dart';

class TodayLogPanel extends ConsumerStatefulWidget {
  const TodayLogPanel({super.key});

  @override
  ConsumerState<TodayLogPanel> createState() => _TodayLogPanelState();
}

class _TodayLogPanelState extends ConsumerState<TodayLogPanel> {
  final _quickController = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _quickController.dispose();
    super.dispose();
  }

  Future<void> _addQuickNote() async {
    final content = _quickController.text.trim();
    if (content.isEmpty || _saving) return;
    setState(() => _saving = true);
    final succeeded =
        await ref.read(todayLogsControllerProvider.notifier).saveNote(
              content: content,
              occurredAt: DateTime.now(),
            );
    if (!mounted) return;
    setState(() => _saving = false);
    if (succeeded) {
      _quickController.clear();
    } else {
      _showError();
    }
  }

  Future<void> _showEditor([TodayLogEntry? entry]) async {
    final draft = await showDialog<_TodayLogDraft>(
      context: context,
      builder: (_) => _TodayLogEditorDialog(entry: entry),
    );
    if (draft == null || !mounted) return;
    final succeeded =
        await ref.read(todayLogsControllerProvider.notifier).saveNote(
              existing: entry,
              content: draft.content,
              occurredAt: draft.occurredAt,
              eventId: draft.eventId,
              taskId: draft.taskId,
            );
    if (!mounted) return;
    if (!succeeded) _showError();
  }

  Future<void> _delete(TodayLogEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: Text(entry.content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final succeeded =
        await ref.read(todayLogsControllerProvider.notifier).delete(entry.id);
    if (!succeeded && mounted) _showError();
  }

  void _showError() {
    final message = ref.read(todayLogsControllerProvider).error ?? '保存今日记录失败';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(todayLogsControllerProvider);
    final overview = ref.watch(todayOverviewProvider);
    final tasks = ref.watch(tasksControllerProvider).tasks;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.edit_note, color: scheme.primary),
              const SizedBox(width: 8),
              Text('今日记录', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _showEditor(),
                icon: const Icon(Icons.more_time, size: 18),
                label: const Text('补充记录'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '临时做了什么、进展如何，都可以随时记下来。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _quickController,
                  enabled: !_saving,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addQuickNote(),
                  decoration: const InputDecoration(
                    hintText: '记录刚刚做了什么…',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: '保存记录',
                onPressed: _saving ? null : _addQuickNote,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.arrow_upward),
              ),
            ],
          ),
          if (state.loading && state.entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: Center(child: Text('还没有记录，第一条可以从当前进展开始。')),
            )
          else ...[
            const SizedBox(height: 12),
            ...state.entries.map(
              (entry) => _TodayLogTile(
                entry: entry,
                association: _associationLabel(entry, overview, tasks),
                onEdit: () => _showEditor(entry),
                onDelete: () => _delete(entry),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String? _associationLabel(
    TodayLogEntry entry,
    TodayOverview overview,
    List<TaskItem> tasks,
  ) {
    if (entry.eventId != null) {
      for (final event in overview.todayEvents) {
        if (event.id == entry.eventId) return '关联日程：${event.title}';
      }
      return '关联日程';
    }
    if (entry.taskId != null) {
      for (final task in tasks) {
        if (task.id == entry.taskId) return '关联任务：${task.title}';
      }
      return '关联任务';
    }
    return entry.kind == TodayLogKind.note ? null : '自动写入';
  }
}

class _TodayLogTile extends StatelessWidget {
  final TodayLogEntry entry;
  final String? association;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _TodayLogTile({
    required this.entry,
    required this.association,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 14, right: 4),
        leading: SizedBox(
          width: 48,
          child: Text(
            DateFormat('HH:mm').format(entry.occurredAt.toLocal()),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        title: Text(entry.content),
        subtitle: association == null ? null : Text(association!),
        onTap: onEdit,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '编辑记录',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 19),
            ),
            IconButton(
              tooltip: '删除记录',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, size: 19),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayLogDraft {
  final String content;
  final DateTime occurredAt;
  final String? eventId;
  final String? taskId;

  const _TodayLogDraft({
    required this.content,
    required this.occurredAt,
    this.eventId,
    this.taskId,
  });
}

class _TodayLogEditorDialog extends ConsumerStatefulWidget {
  final TodayLogEntry? entry;

  const _TodayLogEditorDialog({this.entry});

  @override
  ConsumerState<_TodayLogEditorDialog> createState() =>
      _TodayLogEditorDialogState();
}

class _TodayLogEditorDialogState extends ConsumerState<_TodayLogEditorDialog> {
  late final TextEditingController _contentController;
  late DateTime _occurredAt;
  late String _association;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _contentController = TextEditingController(text: entry?.content ?? '');
    _occurredAt = entry?.occurredAt.toLocal() ?? DateTime.now();
    _association = entry?.eventId != null
        ? 'event:${entry!.eventId}'
        : entry?.taskId != null
            ? 'task:${entry!.taskId}'
            : '';
  }

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        _occurredAt.year,
        _occurredAt.month,
        _occurredAt.day,
        selected.hour,
        selected.minute,
      );
    });
  }

  void _save() {
    final content = _contentController.text.trim();
    if (content.isEmpty) return;
    final separator = _association.indexOf(':');
    final id = separator < 0 ? null : _association.substring(separator + 1);
    Navigator.pop(
      context,
      _TodayLogDraft(
        content: content,
        occurredAt: _occurredAt,
        eventId: _association.startsWith('event:') ? id : null,
        taskId: _association.startsWith('task:') ? id : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(todayOverviewProvider);
    final tasks = ref.watch(tasksControllerProvider).tasks;
    final eventIds = <String>{};
    final events =
        overview.todayEvents.where((event) => eventIds.add(event.id)).toList();
    return AlertDialog(
      title: Text(widget.entry == null ? '补充今日记录' : '编辑今日记录'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _contentController,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: '实际做了什么？',
                hintText: '例如：临时和客户确认了上线细节，还剩报价需要补充',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _association,
                    decoration: const InputDecoration(labelText: '关联事项（可选）'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不关联')),
                      ...events.map(
                        (event) => DropdownMenuItem(
                          value: 'event:${event.id}',
                          child: Text('日程：${event.title}',
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      ...tasks.take(30).map(
                            (task) => DropdownMenuItem(
                              value: 'task:${task.id}',
                              child: Text('任务：${task.title}',
                                  overflow: TextOverflow.ellipsis),
                            ),
                          ),
                    ],
                    onChanged: (value) =>
                        setState(() => _association = value ?? ''),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(DateFormat('HH:mm').format(_occurredAt)),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
