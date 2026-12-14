import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

class TasksPage extends ConsumerWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tasksControllerProvider);

    ref.listen(tasksControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next.error!)));
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('任务'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: '同步',
            onPressed: () => ref.read(calendarControllerProvider.notifier).sync(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(calendarControllerProvider.notifier).sync(),
        child: state.rootTasks.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('还没有任务，点右下角新建，或让 AI 帮你拆解')),
                ],
              )
            : ListView.builder(
                itemCount: state.rootTasks.length,
                itemBuilder: (context, index) {
                  final task = state.rootTasks[index];
                  final children = state.childrenOf(task.id);
                  return _TaskTile(task: task, children: children);
                },
              ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => showTaskEditor(context, null),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _TaskTile extends ConsumerWidget {
  final TaskItem task;
  final List<TaskItem> children;
  const _TaskTile({required this.task, required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(tasksControllerProvider.notifier);
    final tile = ListTile(
      leading: Checkbox(
        value: task.isDone,
        onChanged: (_) => controller.toggleDone(task),
      ),
      title: Text(
        task.title,
        style: task.isDone
            ? const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey)
            : null,
      ),
      subtitle: Text(_subtitle()),
      trailing: _priorityBadge(context),
      onTap: () => showTaskEditor(context, task),
      onLongPress: () => _confirmDelete(context, ref),
    );
    if (children.isEmpty) return tile;
    return ExpansionTile(
      title: tile,
      initiallyExpanded: true,
      children: [
        ...children.map((child) => Padding(
              padding: const EdgeInsets.only(left: 24),
              child: ListTile(
                dense: true,
                leading: Checkbox(
                  value: child.isDone,
                  onChanged: (_) => controller.toggleDone(child),
                ),
                title: Text(
                  child.title,
                  style: child.isDone
                      ? const TextStyle(decoration: TextDecoration.lineThrough, color: Colors.grey)
                      : null,
                ),
                subtitle: child.estimatedMinutes != null ? Text('预计 ${child.estimatedMinutes} 分钟') : null,
                onTap: () => showTaskEditor(context, child),
              ),
            )),
      ],
    );
  }

  String _subtitle() {
    final parts = <String>[];
    if (task.estimatedMinutes != null) parts.add('预计 ${task.estimatedMinutes} 分钟');
    if (task.dueAt != null) parts.add('截止 ${DateFormat('MM-dd HH:mm').format(task.dueAt!.toLocal())}');
    if (task.source == 'AI') parts.add('AI 创建');
    return parts.join(' · ');
  }

  Widget? _priorityBadge(BuildContext context) {
    if (task.priority == 0) return null;
    const labels = {1: '低', 2: '中', 3: '高'};
    final colors = {1: Colors.blueGrey, 2: Colors.orange, 3: Colors.red};
    return Chip(
      label: Text(labels[task.priority]!, style: const TextStyle(fontSize: 12)),
      backgroundColor: colors[task.priority]!.withValues(alpha: 0.15),
      visualDensity: VisualDensity.compact,
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除任务'),
        content: Text('确定删除「${task.title}」吗？子任务会一并删除。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(tasksControllerProvider.notifier).deleteTask(task.id);
    }
  }
}

/// 新建/编辑任务对话框（父任务可选，用于手动添加子任务）
Future<void> showTaskEditor(BuildContext context, TaskItem? task, {String? parentId}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (context) => _TaskEditorSheet(task: task, parentId: parentId ?? task?.parentId),
  );
}

class _TaskEditorSheet extends ConsumerStatefulWidget {
  final TaskItem? task;
  final String? parentId;
  const _TaskEditorSheet({this.task, this.parentId});

  @override
  ConsumerState<_TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends ConsumerState<_TaskEditorSheet> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _estimateController = TextEditingController();
  int _priority = 0;
  DateTime? _dueAt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    if (task != null) {
      _titleController.text = task.title;
      _notesController.text = task.notes ?? '';
      _estimateController.text = task.estimatedMinutes?.toString() ?? '';
      _priority = task.priority;
      _dueAt = task.dueAt?.toLocal();
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    _estimateController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final ok = await ref.read(tasksControllerProvider.notifier).saveTask(
          id: widget.task?.id,
          title: _titleController.text.trim(),
          notes: _notesController.text.trim().isEmpty ? null : _notesController.text.trim(),
          priority: _priority,
          dueAt: _dueAt,
          estimatedMinutes: int.tryParse(_estimateController.text),
          parentId: widget.parentId,
        );
    if (mounted) {
      setState(() => _saving = false);
      if (ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.task == null ? '新建任务' : '编辑任务',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _titleController,
              autofocus: true,
              decoration: const InputDecoration(labelText: '标题', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '备注（可选）', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _estimateController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '预计时长（分钟）',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _priority,
                    decoration: const InputDecoration(labelText: '优先级', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('无')),
                      DropdownMenuItem(value: 1, child: Text('低')),
                      DropdownMenuItem(value: 2, child: Text('中')),
                      DropdownMenuItem(value: 3, child: Text('高')),
                    ],
                    onChanged: (v) => setState(() => _priority = v ?? 0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(_dueAt == null
                  ? '设置截止时间（可选）'
                  : DateFormat('yyyy-MM-dd HH:mm').format(_dueAt!)),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _dueAt ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2035),
                );
                if (date == null || !mounted) return;
                final time = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_dueAt ?? DateTime.now()),
                );
                if (time == null || !mounted) return;
                setState(() => _dueAt = DateTime(date.year, date.month, date.day, time.hour, time.minute));
              },
              trailing: _dueAt == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _dueAt = null),
                    ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _saving
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('保存'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
