import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/calendar/presentation/event_edit_page.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';
import 'package:smart_calendar/features/tasks/presentation/tasks_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  List<CalendarEvent> _events = const [];
  List<TaskItem> _tasks = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final userId = ref.read(authControllerProvider).user?.id;
    if (userId == null) return;
    final db = ref.read(localDbProvider);
    final events =
        await db.eventsInRange(userId, DateTime(2000), DateTime(2100));
    final tasks = await db.allTasks(userId);
    if (!mounted) return;
    setState(() {
      _events = events;
      _tasks = tasks;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(calendarControllerProvider.select((state) => state.monthEvents),
        (_, __) => _load());
    ref.listen(tasksControllerProvider.select((state) => state.tasks),
        (_, __) => _load());
    final query = _controller.text.trim().toLowerCase();
    bool matches(String? value) =>
        value?.toLowerCase().contains(query) ?? false;
    final events = query.isEmpty
        ? const <CalendarEvent>[]
        : _events
            .where((event) =>
                matches(event.title) ||
                matches(event.description) ||
                matches(event.location))
            .toList();
    final tasks = query.isEmpty
        ? const <TaskItem>[]
        : _tasks
            .where((task) => matches(task.title) || matches(task.notes))
            .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('全局搜索'),
        actions: [
          IconButton(
            tooltip: '刷新本地索引',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            children: [
              TextField(
                controller: _controller,
                autofocus: Platform.isWindows,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: '搜索日程、任务、备注和地点',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Text(Platform.isWindows
                  ? 'Ctrl + Shift + F 可全局打开搜索'
                  : '可搜索日程标题、任务内容、备注和地点'),
              const SizedBox(height: 24),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (query.isEmpty)
                const _SearchEmpty(
                    icon: Icons.manage_search, text: '输入关键词，跨日程与任务查找')
              else if (events.isEmpty && tasks.isEmpty)
                const _SearchEmpty(icon: Icons.search_off, text: '没有找到匹配内容')
              else ...[
                if (events.isNotEmpty) ...[
                  Text('日程 · ${events.length}',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ...events.map((event) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.event_outlined),
                          title: Text(event.title),
                          subtitle: Text(
                            '${DateFormat('yyyy-MM-dd HH:mm').format(event.localStart)}${event.description?.isNotEmpty == true ? '\n${event.description}' : ''}',
                          ),
                          onTap: () => showEventEditor(context, event),
                        ),
                      )),
                  const SizedBox(height: 20),
                ],
                if (tasks.isNotEmpty) ...[
                  Text('任务 · ${tasks.length}',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ...tasks.map((task) => Card(
                        child: ListTile(
                          leading: Icon(task.isDone
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked),
                          title: Text(task.title),
                          subtitle: task.notes?.isNotEmpty == true
                              ? Text(task.notes!)
                              : task.dueAt != null
                                  ? Text(
                                      '截止 ${DateFormat('yyyy-MM-dd HH:mm').format(task.dueAt!.toLocal())}')
                                  : null,
                          onTap: () => showTaskEditor(context, task),
                        ),
                      )),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchEmpty extends StatelessWidget {
  final IconData icon;
  final String text;
  const _SearchEmpty({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80),
      child: Column(children: [
        Icon(icon, size: 42, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        Text(text),
      ]),
    );
  }
}
