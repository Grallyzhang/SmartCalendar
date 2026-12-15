import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/ai_chat/application/ai_controller.dart';
import 'package:smart_calendar/features/ai_chat/presentation/embedded_ai_assistant.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

class TasksPage extends ConsumerWidget {
  const TasksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tasksControllerProvider);

    ref.listen(tasksControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(next.error!)));
      }
    });

    final isWindows = Platform.isWindows;
    return Scaffold(
      endDrawer: Drawer(
        width: 420,
        child: EmbeddedAiAssistant(
          requestContext: AiRequestContext(
            surface: '任务',
            selectedDate: DateTime.now(),
            visibleItems: [
              '当前视图：${_viewTitle(state)}',
              ...state.filteredRootTasks.take(40).map(
                    (task) =>
                        '任务 ID=${task.id}：${task.title}（${task.status}，优先级 ${task.priority}）',
                  ),
            ],
          ),
          suggestions: const [
            '按优先级和截止时间整理当前任务',
            '把最复杂的任务拆成可执行的子任务',
            '把今天最重要的任务排入日历',
          ],
        ),
      ),
      appBar: AppBar(
        title: Text(isWindows ? _viewTitle(state) : '任务'),
        actions: [
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.smart_toy_outlined),
              tooltip: '任务 AI 助手',
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: '同步',
            onPressed: () =>
                ref.read(calendarControllerProvider.notifier).sync(),
          ),
          if (isWindows)
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: FilledButton.icon(
                onPressed: () => _showNewTask(context, state),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新建任务'),
              ),
            ),
        ],
      ),
      body: isWindows
          ? _WindowsTasksBody(state: state)
          : _AndroidTasksBody(state: state),
      floatingActionButton: isWindows
          ? null
          : FloatingActionButton(
              onPressed: () => showTaskEditor(context, null),
              child: const Icon(Icons.add),
            ),
    );
  }

  void _showNewTask(BuildContext context, TasksState state) {
    final now = DateTime.now();
    showTaskEditor(
      context,
      null,
      initialListId: state.view == TaskView.list ? state.selectedListId : null,
      initialTagIds: state.view == TaskView.tag && state.selectedTagId != null
          ? [state.selectedTagId!]
          : const [],
      initialMyDayDate: state.view == TaskView.myDay
          ? DateTime(now.year, now.month, now.day)
          : null,
    );
  }
}

String _viewTitle(TasksState state) {
  switch (state.view) {
    case TaskView.inbox:
      return '收集箱';
    case TaskView.myDay:
      return '我的一天';
    case TaskView.list:
      for (final list in state.lists) {
        if (list.id == state.selectedListId) return list.name;
      }
      return '清单';
    case TaskView.tag:
      for (final tag in state.tags) {
        if (tag.id == state.selectedTagId) return '# ${tag.name}';
      }
      return '标签';
  }
}

class _WindowsTasksBody extends ConsumerWidget {
  final TasksState state;
  const _WindowsTasksBody({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        SizedBox(width: 272, child: _TaskNavigation(state: state)),
        const VerticalDivider(width: 1),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                children: [
                  if (state.loading)
                    const LinearProgressIndicator(minHeight: 2),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                    child: Row(
                      children: [
                        Text('${state.activeRootTasks.length} 项待完成',
                            style: Theme.of(context).textTheme.titleSmall),
                        const Spacer(),
                        PopupMenuButton<TaskSort>(
                          tooltip: '排序方式',
                          initialValue: state.sort,
                          onSelected: ref
                              .read(tasksControllerProvider.notifier)
                              .setSort,
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                                value: TaskSort.sortOrder, child: Text('按排序值')),
                            PopupMenuItem(
                                value: TaskSort.priority, child: Text('按优先级')),
                            PopupMenuItem(
                                value: TaskSort.dueAt, child: Text('按截止时间')),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.sort, size: 20),
                                SizedBox(width: 4),
                                Text('排序'),
                              ],
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: state.completedRootTasks.isEmpty
                              ? null
                              : () => _clearCompleted(context, ref),
                          icon: const Icon(Icons.cleaning_services_outlined,
                              size: 18),
                          label: const Text('清除已完成'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: _WindowsTaskList(state: state)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TaskNavigation extends ConsumerWidget {
  final TasksState state;
  const _TaskNavigation({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(tasksControllerProvider.notifier);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
        children: [
          _navigationTile(
            context,
            icon: Icons.inbox_outlined,
            label: '收集箱',
            selected: state.view == TaskView.inbox,
            onTap: () => controller.selectView(TaskView.inbox),
          ),
          _navigationTile(
            context,
            icon: Icons.wb_sunny_outlined,
            label: '我的一天',
            selected: state.view == TaskView.myDay,
            onTap: () => controller.selectView(TaskView.myDay),
          ),
          _sectionHeader(
            context,
            '清单',
            () => _showCreateListDialog(context, ref),
          ),
          ...state.activeLists.map((list) => _navigationTile(
                context,
                icon: Icons.list_alt,
                label: list.name,
                selected: state.view == TaskView.list &&
                    state.selectedListId == list.id,
                onTap: () =>
                    controller.selectView(TaskView.list, listId: list.id),
                trailing: IconButton(
                  tooltip: '归档清单',
                  icon: const Icon(Icons.archive_outlined, size: 19),
                  onPressed: () => controller.setListArchived(list, true),
                ),
              )),
          if (state.archivedLists.isNotEmpty)
            ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: const Icon(Icons.archive_outlined),
              title: Text('已归档 (${state.archivedLists.length})'),
              children: state.archivedLists
                  .map((list) => _navigationTile(
                        context,
                        icon: Icons.list_alt,
                        label: list.name,
                        selected: state.view == TaskView.list &&
                            state.selectedListId == list.id,
                        onTap: () => controller.selectView(TaskView.list,
                            listId: list.id),
                        trailing: IconButton(
                          tooltip: '恢复清单',
                          icon: const Icon(Icons.unarchive_outlined, size: 19),
                          onPressed: () =>
                              controller.setListArchived(list, false),
                        ),
                      ))
                  .toList(),
            ),
          _sectionHeader(
            context,
            '标签',
            () => _showCreateTagDialog(context, ref),
          ),
          ...state.tags.map((tag) => _navigationTile(
                context,
                icon: Icons.label_outline,
                label: tag.name,
                selected:
                    state.view == TaskView.tag && state.selectedTagId == tag.id,
                onTap: () => controller.selectView(TaskView.tag, tagId: tag.id),
              )),
        ],
      ),
    );
  }

  Widget _sectionHeader(
      BuildContext context, String title, VoidCallback onAdd) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 0, 4),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          const Spacer(),
          IconButton(
            onPressed: onAdd,
            tooltip: '新建$title',
            icon: const Icon(Icons.add, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _navigationTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return ListTile(
      dense: true,
      selected: selected,
      selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon, size: 21),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class _WindowsTaskList extends ConsumerWidget {
  final TasksState state;
  const _WindowsTaskList({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = state.activeRootTasks;
    final completed = state.completedRootTasks;
    return RefreshIndicator(
      onRefresh: () => ref.read(calendarControllerProvider.notifier).sync(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (active.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 100),
              child: Column(
                children: [
                  const Icon(Icons.task_alt, size: 40),
                  const SizedBox(height: 12),
                  Text(state.view == TaskView.myDay
                      ? '今天还没有任务，只有显式加入的任务会显示在这里'
                      : '当前视图没有待完成任务'),
                ],
              ),
            )
          else
            ...active.map((task) => _windowsTaskCard(context, state, task)),
          if (completed.isNotEmpty) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: Icon(
                  state.showCompleted ? Icons.expand_less : Icons.expand_more),
              title: Text('已完成 (${completed.length})'),
              onTap: () => ref
                  .read(tasksControllerProvider.notifier)
                  .setShowCompleted(!state.showCompleted),
            ),
            if (state.showCompleted)
              ...completed
                  .map((task) => _windowsTaskCard(context, state, task)),
          ],
        ],
      ),
    );
  }

  Widget _windowsTaskCard(
      BuildContext context, TasksState state, TaskItem task) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainer,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: _TaskTile(task: task, children: state.childrenOf(task.id)),
    );
  }
}

class _AndroidTasksBody extends ConsumerWidget {
  final TasksState state;
  const _AndroidTasksBody({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      onRefresh: () => ref.read(calendarControllerProvider.notifier).sync(),
      child: state.rootTasks.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 120),
                Icon(Icons.task_alt, size: 40),
                SizedBox(height: 12),
                Center(child: Text('还没有任务，点击新建，或让 AI 帮你拆解')),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: state.rootTasks.length,
              itemBuilder: (context, index) {
                final task = state.rootTasks[index];
                return _TaskTile(
                    task: task, children: state.childrenOf(task.id));
              },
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
    final state = ref.watch(tasksControllerProvider);
    final subtitle = _subtitle(state);
    final tile = ListTile(
      leading: Checkbox(
        value: task.isDone,
        onChanged: (_) => _toggleTask(context, ref, task),
      ),
      title: Text(
        task.title,
        style: task.isDone
            ? const TextStyle(
                decoration: TextDecoration.lineThrough, color: Colors.grey)
            : null,
      ),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (Platform.isWindows)
            IconButton(
              tooltip: task.isInMyDayOn(DateTime.now()) ? '移出我的一天' : '加入我的一天',
              icon: Icon(task.isInMyDayOn(DateTime.now())
                  ? Icons.wb_sunny
                  : Icons.wb_sunny_outlined),
              onPressed: () => controller.toggleMyDay(task),
            ),
          if (task.priority != 0) _priorityBadge(context)!,
        ],
      ),
      onTap: () => showTaskEditor(context, task),
      onLongPress: () => _confirmDelete(context, ref),
    );
    if (children.isEmpty) return tile;
    return ExpansionTile(
      title: tile,
      initiallyExpanded: true,
      children: children
          .map((child) => Padding(
                padding: const EdgeInsets.only(left: 24),
                child: _TaskTile(task: child, children: const []),
              ))
          .toList(),
    );
  }

  String _subtitle(TasksState state) {
    final parts = <String>[];
    if (task.estimatedMinutes != null) {
      parts.add('预计 ${task.estimatedMinutes} 分钟');
    }
    if (task.dueAt != null) {
      parts
          .add('截止 ${DateFormat('MM-dd HH:mm').format(task.dueAt!.toLocal())}');
    }
    if (task.listId != null) {
      for (final list in state.lists) {
        if (list.id == task.listId) {
          parts.add(list.name);
          break;
        }
      }
    }
    if (task.myDayDate != null) parts.add('我的一天');
    final tagNames = state.tags
        .where((tag) => task.tagIds.contains(tag.id))
        .map((tag) => '#${tag.name}');
    parts.addAll(tagNames);
    if (task.source == 'AI') parts.add('AI 创建');
    return parts.join(' · ');
  }

  Widget? _priorityBadge(BuildContext context) {
    if (task.priority == 0) return null;
    const labels = {1: '低', 2: '中', 3: '高'};
    const colors = {1: Colors.blueGrey, 2: Colors.orange, 3: Colors.red};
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
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(tasksControllerProvider.notifier).deleteTask(task.id);
    }
  }
}

Future<void> _toggleTask(
    BuildContext context, WidgetRef ref, TaskItem task) async {
  final wasDone = task.isDone;
  final controller = ref.read(tasksControllerProvider.notifier);
  final ok = await controller.toggleDone(task);
  if (!ok || wasDone || !context.mounted) return;
  _showTaskSnackBar(
    context,
    '已完成「${task.title}」',
    onUndo: () => controller.restoreTask(task),
  );
}

Future<void> _clearCompleted(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(tasksControllerProvider.notifier);
  final cleared = await controller.clearCompleted();
  if (cleared.isEmpty || !context.mounted) return;
  _showTaskSnackBar(
    context,
    '已清除 ${cleared.length} 项已完成任务',
    onUndo: () => controller.restoreTasks(cleared),
  );
}

void _showTaskSnackBar(
  BuildContext context,
  String message, {
  Future<bool> Function()? onUndo,
}) {
  _showTaskSnackBarOn(ScaffoldMessenger.of(context), message, onUndo: onUndo);
}

void _showTaskSnackBarOn(
  ScaffoldMessengerState messenger,
  String message, {
  Future<bool> Function()? onUndo,
}) {
  messenger.hideCurrentSnackBar();
  final duration = Duration(seconds: onUndo == null ? 2 : 5);
  late final Timer timer;
  final controller = messenger.showSnackBar(
    SnackBar(
      duration: duration,
      content: Text(message),
      action: onUndo == null
          ? null
          : SnackBarAction(
              label: '撤销',
              onPressed: () async {
                timer.cancel();
                messenger.hideCurrentSnackBar();
                final restored = await onUndo();
                if (!messenger.mounted) return;
                _showTaskSnackBarOn(messenger, restored ? '已撤销' : '撤销失败，请重试');
              },
            ),
    ),
  );
  // Windows 悬停会暂停 Material 默认计时器，独立计时确保提示不会常驻。
  timer = Timer(duration, controller.close);
}

Future<void> _showCreateListDialog(BuildContext context, WidgetRef ref) {
  return _showNameDialog(
    context,
    title: '新建清单',
    onSave: ref.read(tasksControllerProvider.notifier).createList,
  );
}

Future<void> _showCreateTagDialog(BuildContext context, WidgetRef ref) {
  return _showNameDialog(
    context,
    title: '新建标签',
    onSave: ref.read(tasksControllerProvider.notifier).createTag,
  );
}

Future<void> _showNameDialog(
  BuildContext context, {
  required String title,
  required Future<bool> Function(String name) onSave,
}) async {
  final controller = TextEditingController();
  var saving = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(
              labelText: '名称', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => FilledButton(
              onPressed: saving || controller.text.trim().isEmpty
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final ok = await onSave(controller.text);
                      if (!context.mounted) return;
                      if (ok) {
                        Navigator.pop(context);
                      } else {
                        setState(() => saving = false);
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('创建'),
            ),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

/// 新建/编辑任务；Android 保持底部弹窗，Windows 使用对话框。
Future<void> showTaskEditor(
  BuildContext context,
  TaskItem? task, {
  String? parentId,
  String? initialListId,
  DateTime? initialMyDayDate,
  List<String> initialTagIds = const [],
}) async {
  final editor = _TaskEditorSheet(
    task: task,
    parentId: parentId ?? task?.parentId,
    initialListId: initialListId,
    initialMyDayDate: initialMyDayDate,
    initialTagIds: initialTagIds,
  );
  if (Platform.isWindows) {
    await showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: SizedBox(width: 560, child: editor),
      ),
    );
    return;
  }
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (context) => editor,
  );
}

class _TaskEditorSheet extends ConsumerStatefulWidget {
  final TaskItem? task;
  final String? parentId;
  final String? initialListId;
  final DateTime? initialMyDayDate;
  final List<String> initialTagIds;

  const _TaskEditorSheet({
    this.task,
    this.parentId,
    this.initialListId,
    this.initialMyDayDate,
    this.initialTagIds = const [],
  });

  @override
  ConsumerState<_TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends ConsumerState<_TaskEditorSheet> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _estimateController = TextEditingController();
  final _sortOrderController = TextEditingController(text: '0');
  int _priority = 0;
  DateTime? _dueAt;
  DateTime? _myDayDate;
  String? _listId;
  Set<String> _tagIds = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    _titleController.text = task?.title ?? '';
    _notesController.text = task?.notes ?? '';
    _estimateController.text = task?.estimatedMinutes?.toString() ?? '';
    _sortOrderController.text = (task?.sortOrder ?? 0).toString();
    _priority = task?.priority ?? 0;
    _dueAt = task?.dueAt?.toLocal();
    _myDayDate = (task?.myDayDate ?? widget.initialMyDayDate)?.toLocal();
    _listId = task?.listId ?? widget.initialListId;
    _tagIds = {...(task?.tagIds ?? widget.initialTagIds)};
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    _estimateController.dispose();
    _sortOrderController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) return;
    setState(() => _saving = true);
    final ok = await ref.read(tasksControllerProvider.notifier).saveTask(
          id: widget.task?.id,
          title: _titleController.text.trim(),
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          priority: _priority,
          dueAt: _dueAt,
          myDayDate: _myDayDate,
          estimatedMinutes: int.tryParse(_estimateController.text),
          parentId: widget.parentId,
          listId: _listId,
          sortOrder: int.tryParse(_sortOrderController.text) ?? 0,
          tagIds: _tagIds.toList(),
        );
    if (mounted) {
      setState(() => _saving = false);
      if (ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(tasksControllerProvider);
    final selectableLists = [...state.activeLists];
    if (_listId != null &&
        selectableLists.every((list) => list.id != _listId)) {
      selectableLists
          .addAll(state.archivedLists.where((list) => list.id == _listId));
    }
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
              decoration: const InputDecoration(
                  labelText: '标题', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: '备注（可选）', border: OutlineInputBorder()),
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
                    decoration: const InputDecoration(
                        labelText: '优先级', border: OutlineInputBorder()),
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
            DropdownButtonFormField<String>(
              initialValue: _listId ?? '',
              decoration: const InputDecoration(
                  labelText: '所属清单', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem(value: '', child: Text('收集箱（无清单）')),
                ...selectableLists.map((list) => DropdownMenuItem(
                    value: list.id,
                    child: Text(
                        list.isArchived ? '${list.name}（已归档）' : list.name))),
              ],
              onChanged: (value) =>
                  setState(() => _listId = value == '' ? null : value),
            ),
            const SizedBox(height: 12),
            if (state.tags.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: state.tags
                    .map((tag) => FilterChip(
                          label: Text(tag.name),
                          selected: _tagIds.contains(tag.id),
                          onSelected: (selected) => setState(() {
                            if (selected) {
                              _tagIds.add(tag.id);
                            } else {
                              _tagIds.remove(tag.id);
                            }
                          }),
                        ))
                    .toList(),
              )
            else
              Text('暂无标签，可在 Windows 任务侧边栏创建',
                  style: Theme.of(context).textTheme.bodySmall),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.wb_sunny_outlined),
              title: const Text('加入我的一天'),
              subtitle: Text(_myDayDate == null
                  ? '不会按截止时间自动加入'
                  : DateFormat('yyyy-MM-dd').format(_myDayDate!)),
              value: _myDayDate != null,
              onChanged: (enabled) => setState(() {
                if (enabled) {
                  final now = DateTime.now();
                  _myDayDate = DateTime(now.year, now.month, now.day);
                } else {
                  _myDayDate = null;
                }
              }),
            ),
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
                if (date == null || !context.mounted) return;
                final time = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_dueAt ?? DateTime.now()),
                );
                if (time == null || !mounted) return;
                setState(() => _dueAt = DateTime(
                    date.year, date.month, date.day, time.hour, time.minute));
              },
              trailing: _dueAt == null
                  ? null
                  : IconButton(
                      tooltip: '清除截止时间',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _dueAt = null),
                    ),
            ),
            TextField(
              controller: _sortOrderController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '排序值（越小越靠前）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('保存'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
