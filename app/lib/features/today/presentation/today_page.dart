import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/notifications/reminder_service.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/core/utils/quick_add_parser.dart';
import 'package:smart_calendar/features/ai_chat/application/ai_controller.dart';
import 'package:smart_calendar/features/ai_chat/presentation/embedded_ai_assistant.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/calendar/presentation/event_edit_page.dart';
import 'package:smart_calendar/features/review/presentation/daily_review_card.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';
import 'package:smart_calendar/features/tasks/presentation/tasks_page.dart';
import 'package:smart_calendar/features/today/application/today_controller.dart';
import 'package:smart_calendar/features/today/application/today_logs_controller.dart';
import 'package:smart_calendar/features/today/presentation/pending_review_dialog.dart';
import 'package:smart_calendar/features/today/presentation/today_log_panel.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  final _quickAddController = TextEditingController();
  bool _addingTask = false;

  @override
  void dispose() {
    _quickAddController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(todayOverviewProvider);
    final calendar = ref.watch(calendarControllerProvider);
    final now = overview.now;
    final pendingReviews = ref.watch(pendingReviewsProvider).valueOrNull ??
        ref.read(reminderServiceProvider).pendingReviews;
    final todayLogs = ref.watch(todayLogsControllerProvider).entries;
    final aiContext = AiRequestContext(
      surface: '今日',
      selectedDate: now,
      todayLogs: todayLogs,
      visibleItems: [
        ...overview.todayEvents.take(20).map(
              (event) =>
                  '日程 ID=${event.id}：${event.title}，${DateFormat('HH:mm').format(event.localStart)}-${DateFormat('HH:mm').format(event.localEnd)}',
            ),
        ...overview.dueTasks.take(20).map(
              (task) => '今日到期任务 ID=${task.id}：${task.title}（${task.status}）',
            ),
      ],
    );

    return Scaffold(
      endDrawer: Drawer(
        width: 420,
        child: EmbeddedAiAssistant(
          requestContext: aiContext,
          suggestions: const [
            '根据今日记录总结实际进展和未完成事项',
            '结合现在的日程和任务，帮我重新安排今天',
            '把今日记录里需要跟进的内容整理成任务',
          ],
        ),
      ),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('今天'),
            Text(
              DateFormat('M月d日 EEEE', 'zh_CN').format(now),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.smart_toy_outlined),
              tooltip: '今日 AI 助手',
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
          if (calendar.syncing)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              icon: const Icon(Icons.sync),
              tooltip: '同步',
              onPressed: () =>
                  ref.read(calendarControllerProvider.notifier).sync(),
            ),
          if (Platform.isWindows)
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: FilledButton.icon(
                onPressed: () => showEventEditor(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('新建日程'),
              ),
            )
          else
            IconButton(
              tooltip: '新建日程',
              onPressed: () => showEventEditor(context),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1050;
          final horizontalPadding = wide ? 28.0 : 20.0;
          if (wide) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                  horizontalPadding, 8, horizontalPadding, 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildQuickAdd(),
                          const SizedBox(height: 24),
                          _buildTimeline(overview),
                          const SizedBox(height: 24),
                          const TodayLogPanel(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 340,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _buildSidePanels(overview, pendingReviews),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(
                horizontalPadding, 8, horizontalPadding, 32),
            children: [
              _buildQuickAdd(),
              const SizedBox(height: 20),
              ..._buildSidePanels(overview, pendingReviews),
              const SizedBox(height: 24),
              _buildTimeline(overview),
              const SizedBox(height: 24),
              const TodayLogPanel(),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildSidePanels(
      TodayOverview overview, List<PendingReview> pendingReviews) {
    return [
      if (pendingReviews.isNotEmpty) ...[
        _PendingReviewsPanel(reviews: pendingReviews),
        const SizedBox(height: 16),
      ],
      _CurrentEventCard(overview: overview),
      const SizedBox(height: 16),
      _NextEventCard(event: overview.nextEvent, now: overview.now),
      const SizedBox(height: 16),
      _TaskPanel(overview: overview),
      const SizedBox(height: 16),
      const DailyReviewCard(),
    ];
  }

  Widget _buildQuickAdd() {
    return TextField(
      controller: _quickAddController,
      enabled: !_addingTask,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _addTask(),
      decoration: InputDecoration(
        hintText: '快速添加任务，按回车保存',
        prefixIcon: const Icon(Icons.add_task_outlined),
        suffixIcon: IconButton(
          tooltip: '添加任务',
          onPressed: _addingTask ? null : _addTask,
          icon: _addingTask
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.arrow_forward),
        ),
      ),
    );
  }

  Future<void> _addTask() async {
    final title = _quickAddController.text.trim();
    if (title.isEmpty || _addingTask) return;
    setState(() => _addingTask = true);
    final result = parseQuickAdd(title);
    final ok = result.isEvent
        ? await ref.read(calendarControllerProvider.notifier).saveEvent(
            title: result.title,
            startLocal: result.startLocal!,
            endLocal: result.endLocal!,
            isAllDay: false)
        : await ref
            .read(tasksControllerProvider.notifier)
            .saveTask(title: result.title);
    if (!mounted) return;
    setState(() => _addingTask = false);
    if (ok) {
      _quickAddController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.isEvent ? '日程已创建' : '已添加到未安排任务')));
    } else {
      final message = ref.read(tasksControllerProvider).error ?? '添加任务失败';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Widget _buildTimeline(TodayOverview overview) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('今日时间线', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (overview.todayEvents.isEmpty)
          const _EmptyPanel(
            icon: Icons.event_available_outlined,
            title: '今天还没有日程',
            subtitle: '点击右上角新建日程，留出专注和休息时间。',
          )
        else
          ...overview.todayEvents.map(
            (event) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TimelineEventTile(
                event: event,
                now: overview.now,
                isCurrent: event.id == overview.currentEvent?.id,
              ),
            ),
          ),
      ],
    );
  }
}

class _PendingReviewsPanel extends ConsumerWidget {
  final List<PendingReview> reviews;
  const _PendingReviewsPanel({required this.reviews});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return _Panel(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                Icon(Icons.fact_check_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Text('待复盘 · ${reviews.length}',
                    style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
          ),
          ...reviews.map(
            (review) => ListTile(
              dense: true,
              title: Text(review.event.title,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  '已于 ${DateFormat('M月d日 HH:mm').format(review.event.localEnd)} 结束'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showPendingReviewDialog(context, ref, review),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text('未响应的日程不会自动标记完成。'),
          ),
        ],
      ),
    );
  }
}

class _CurrentEventCard extends ConsumerWidget {
  final TodayOverview overview;
  const _CurrentEventCard({required this.overview});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = overview.currentEvent;
    final scheme = Theme.of(context).colorScheme;
    if (event == null) {
      return const _EmptyPanel(
        icon: Icons.self_improvement_outlined,
        title: '现在没有进行中的日程',
        subtitle: '可以休息，或从下方未安排任务中选择一件事。',
      );
    }

    TaskItem? linkedTask;
    for (final task in ref.watch(tasksControllerProvider).tasks) {
      if (task.id == event.taskId) {
        linkedTask = task;
        break;
      }
    }

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.play_circle_fill,
                  size: 18, color: scheme.onPrimaryContainer),
              const SizedBox(width: 6),
              Text('进行中', style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              if (overview.currentEvents.length > 1)
                PopupMenuButton<String>(
                  tooltip: '切换当前事项',
                  icon: const Icon(Icons.swap_horiz),
                  onSelected: (id) => ref
                      .read(todayControllerProvider.notifier)
                      .selectCurrentEvent(id),
                  itemBuilder: (context) => overview.currentEvents
                      .map((item) => PopupMenuItem(
                          value: item.id, child: Text(item.title)))
                      .toList(),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            event.title,
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
              '${_eventTime(event)} · 剩余 ${_durationLabel(overview.currentRemaining)}'),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: overview.currentProgress,
              minHeight: 7,
              backgroundColor: scheme.surface.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => showEventEditor(context, event),
                icon: const Icon(Icons.open_in_new, size: 17),
                label: const Text('查看日程'),
              ),
              if (linkedTask != null && !linkedTask.isDone)
                FilledButton.icon(
                  onPressed: () => ref
                      .read(tasksControllerProvider.notifier)
                      .toggleDone(linkedTask!),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('完成关联任务'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NextEventCard extends StatelessWidget {
  final CalendarEvent? event;
  final DateTime now;
  const _NextEventCard({required this.event, required this.now});

  @override
  Widget build(BuildContext context) {
    return _Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.upcoming_outlined),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: event == null
                ? const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('接下来',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      SizedBox(height: 4),
                      Text('暂时没有后续日程'),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('接下来',
                          style: Theme.of(context).textTheme.labelLarge),
                      const SizedBox(height: 6),
                      Text(
                        event!.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                          '${_nextTimeLabel(event!, now)} · ${_untilLabel(event!.localStart.difference(now))}'),
                    ],
                  ),
          ),
          if (event != null)
            IconButton(
              tooltip: '查看日程',
              onPressed: () => showEventEditor(context, event),
              icon: const Icon(Icons.chevron_right),
            ),
        ],
      ),
    );
  }
}

class _TimelineEventTile extends StatelessWidget {
  final CalendarEvent event;
  final DateTime now;
  final bool isCurrent;
  const _TimelineEventTile(
      {required this.event, required this.now, required this.isCurrent});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ended = !event.isAllDay && !event.localEnd.isAfter(now);
    return Material(
      color: isCurrent
          ? scheme.primaryContainer.withValues(alpha: 0.55)
          : scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isCurrent
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: SizedBox(
          width: 84,
          child: Text(
            event.isAllDay
                ? '全天'
                : DateFormat('HH:mm').format(event.localStart),
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        title: Text(event.title),
        subtitle: Text(
          event.isAllDay
              ? '全天日程'
              : '${_eventTime(event)}${ended ? ' · 已结束' : isCurrent ? ' · 进行中' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showEventEditor(context, event),
      ),
    );
  }
}

class _TaskPanel extends ConsumerWidget {
  final TodayOverview overview;
  const _TaskPanel({required this.overview});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Panel(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text('任务', style: Theme.of(context).textTheme.titleMedium),
          ),
          if (overview.dueTasks.isEmpty &&
              overview.overdueTasks.isEmpty &&
              overview.unscheduledTasks.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Text('没有待处理任务'),
            )
          else ...[
            ..._taskGroup(context, ref, '已逾期', overview.overdueTasks,
                urgent: true),
            ..._taskGroup(context, ref, '今天到期', overview.dueTasks),
            ..._taskGroup(context, ref, '未安排', overview.unscheduledTasks),
          ],
        ],
      ),
    );
  }

  List<Widget> _taskGroup(
    BuildContext context,
    WidgetRef ref,
    String title,
    List<TaskItem> tasks, {
    bool urgent = false,
  }) {
    if (tasks.isEmpty) return const [];
    final scheme = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Text(
          '$title · ${tasks.length}',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: urgent ? scheme.error : scheme.onSurfaceVariant,
              ),
        ),
      ),
      ...tasks.map(
        (task) => ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          leading: Checkbox(
            value: task.isDone,
            onChanged: (_) =>
                ref.read(tasksControllerProvider.notifier).toggleDone(task),
          ),
          title: Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: task.estimatedMinutes == null
              ? null
              : Text('预计 ${task.estimatedMinutes} 分钟'),
          onTap: () => showTaskEditor(context, task),
        ),
      ),
    ];
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _Panel({required this.child, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: child,
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _EmptyPanel(
      {required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _Panel(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Icon(icon, size: 32, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(title,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

String _eventTime(CalendarEvent event) =>
    '${DateFormat('HH:mm').format(event.localStart)}–${DateFormat('HH:mm').format(event.localEnd)}';

String _nextTimeLabel(CalendarEvent event, DateTime now) {
  final start = event.localStart;
  final sameDay = start.year == now.year &&
      start.month == now.month &&
      start.day == now.day;
  return sameDay
      ? DateFormat('HH:mm').format(start)
      : DateFormat('M月d日 HH:mm').format(start);
}

String _untilLabel(Duration duration) {
  if (duration.inMinutes < 1) return '即将开始';
  return '${_durationLabel(duration)}后开始';
}

String _durationLabel(Duration? duration) {
  if (duration == null || duration.isNegative) return '0 分钟';
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  if (hours == 0) return '${duration.inMinutes} 分钟';
  if (minutes == 0) return '$hours 小时';
  return '$hours 小时 $minutes 分钟';
}
