import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/ai_chat/application/ai_controller.dart';
import 'package:smart_calendar/features/ai_chat/presentation/embedded_ai_assistant.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'event_edit_page.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  final Set<String> _selectedEventIds = {};
  bool _selectionMode = false;
  bool _batchProcessing = false;

  void _enterSelectionMode([CalendarEvent? event]) {
    setState(() {
      _selectionMode = true;
      if (event != null) _selectedEventIds.add(event.id);
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedEventIds.clear();
    });
  }

  void _toggleEvent(String id) {
    setState(() {
      if (!_selectedEventIds.remove(id)) _selectedEventIds.add(id);
    });
  }

  void _toggleSelectAll(List<CalendarEvent> events) {
    setState(() {
      final ids = events.map((event) => event.id).toSet();
      if (ids.every(_selectedEventIds.contains)) {
        _selectedEventIds.removeAll(ids);
      } else {
        _selectedEventIds.addAll(ids);
      }
    });
  }

  Future<void> _editSelected() async {
    final ids = _selectedEventIds.toList();
    if (ids.isEmpty) return;
    final updated = await showBatchEventEditor(context, ids);
    if (!mounted || !updated) return;
    _exitSelectionMode();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已更新 ${ids.length} 项日程')),
    );
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedEventIds.toList();
    if (ids.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('批量删除日程'),
        content: Text('确定删除选中的 ${ids.length} 项日程吗？重复日程会删除整个系列。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _batchProcessing = true);
    final ok =
        await ref.read(calendarControllerProvider.notifier).deleteEvents(ids);
    if (!mounted) return;
    setState(() => _batchProcessing = false);
    if (ok) {
      _exitSelectionMode();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除 ${ids.length} 项日程')),
      );
    }
  }

  Widget _buildEventCard(CalendarEvent event) {
    return _EventCard(
      event: event,
      selectionMode: _selectionMode,
      selected: _selectedEventIds.contains(event.id),
      onTap: () {
        if (_selectionMode) {
          _toggleEvent(event.id);
        } else {
          showEventEditor(context, event);
        }
      },
      onLongPress: () {
        if (!_selectionMode) _enterSelectionMode(event);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(calendarControllerProvider);
    final controller = ref.read(calendarControllerProvider.notifier);

    ref.listen(calendarControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(next.error!)));
      }
    });

    return Scaffold(
      endDrawer: Drawer(
        width: 420,
        child: EmbeddedAiAssistant(
          requestContext: AiRequestContext(
            surface: '日历',
            selectedDate: state.selectedDay,
            visibleItems: state.selectedDayEvents
                .take(40)
                .map(
                  (event) =>
                      '日程 ID=${event.id}：${event.title}，${DateFormat('yyyy-MM-dd HH:mm').format(event.localStart)} 至 ${DateFormat('HH:mm').format(event.localEnd)}',
                )
                .toList(),
          ),
          suggestions: const [
            '这一天有哪些安排？有没有时间冲突？',
            '在这天找一小时空闲时间安排专注工作',
            '帮我优化这一天的日程安排',
          ],
        ),
      ),
      appBar: _selectionMode
          ? _selectionAppBar(state)
          : _normalAppBar(state, controller),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) return _buildWide(state);
          return _buildNarrow(state);
        },
      ),
      floatingActionButton: Platform.isWindows || _selectionMode
          ? null
          : FloatingActionButton(
              onPressed: () => showEventEditor(context),
              child: const Icon(Icons.add),
            ),
    );
  }

  AppBar _normalAppBar(CalendarState state, CalendarController controller) {
    return AppBar(
      title: const Text('日历'),
      actions: [
        IconButton(
          icon: const Icon(Icons.checklist),
          tooltip: '多选',
          onPressed: state.selectedDayEvents.isEmpty
              ? null
              : () => _enterSelectionMode(),
        ),
        Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.smart_toy_outlined),
            tooltip: '日历 AI 助手',
            onPressed: () => Scaffold.of(context).openEndDrawer(),
          ),
        ),
        if (state.syncing)
          const Padding(
            padding: EdgeInsets.all(16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: '同步',
            onPressed: controller.sync,
          ),
        if (Platform.isWindows)
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: FilledButton.icon(
              onPressed: () => showEventEditor(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('新建日程'),
            ),
          ),
      ],
    );
  }

  AppBar _selectionAppBar(CalendarState state) {
    final events = state.selectedDayEvents;
    final allSelected = events.isNotEmpty &&
        events.every((event) => _selectedEventIds.contains(event.id));
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: '退出多选',
        onPressed: _batchProcessing ? null : _exitSelectionMode,
      ),
      title: Text('已选 ${_selectedEventIds.length} 项'),
      actions: _batchProcessing
          ? const [
              Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ]
          : [
              IconButton(
                icon: const Icon(Icons.select_all),
                tooltip: allSelected ? '取消全选' : '全选',
                onPressed:
                    events.isEmpty ? null : () => _toggleSelectAll(events),
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: '批量编辑',
                onPressed: _selectedEventIds.isEmpty ? null : _editSelected,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: '批量删除',
                onPressed: _selectedEventIds.isEmpty ? null : _deleteSelected,
              ),
            ],
    );
  }

  Widget _buildWide(CalendarState state) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 410,
            child: SingleChildScrollView(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.55)),
                ),
                child: _calendar(state),
              ),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(child: _agenda(state)),
        ],
      ),
    );
  }

  Widget _buildNarrow(CalendarState state) {
    return RefreshIndicator(
      onRefresh: ref.read(calendarControllerProvider.notifier).sync,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _calendar(state)),
          const SliverToBoxAdapter(child: Divider()),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(child: _agendaHeader(state)),
          ),
          if (state.selectedDayEvents.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: Text('这一天没有日程')),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) =>
                      _buildEventCard(state.selectedDayEvents[index]),
                  childCount: state.selectedDayEvents.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _agenda(CalendarState state) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _agendaHeader(state)),
        if (state.selectedDayEvents.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.event_note_outlined,
                    size: 40,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text('这一天没有日程',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text('选择其他日期，或新建一项安排。'),
                ],
              ),
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) =>
                  _buildEventCard(state.selectedDayEvents[index]),
              childCount: state.selectedDayEvents.length,
            ),
          ),
      ],
    );
  }

  Widget _agendaHeader(CalendarState state) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              DateFormat('M月d日 EEEE', 'zh_CN').format(state.selectedDay),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Text(
            '${state.selectedDayEvents.length} 项',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _calendar(CalendarState state) {
    final controller = ref.read(calendarControllerProvider.notifier);
    return TableCalendar<CalendarEvent>(
      locale: 'zh_CN',
      firstDay: DateTime.utc(2020),
      lastDay: DateTime.utc(2035),
      focusedDay: state.focusedDay,
      selectedDayPredicate: (day) => isSameDay(day, state.selectedDay),
      calendarFormat: state.format,
      availableCalendarFormats: const {
        CalendarFormat.month: '月',
        CalendarFormat.week: '周',
      },
      eventLoader: state.eventsForDay,
      onDaySelected: (selected, focused) {
        if (_selectionMode) _exitSelectionMode();
        controller.selectDay(selected);
      },
      onFormatChanged: controller.changeFormat,
      onPageChanged: controller.changeFocusedDay,
      calendarStyle: CalendarStyle(
        todayDecoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          shape: BoxShape.circle,
        ),
        selectedDecoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          shape: BoxShape.circle,
        ),
        markerDecoration: BoxDecoration(
          color: Theme.of(context).colorScheme.tertiary,
          shape: BoxShape.circle,
        ),
      ),
      headerStyle: const HeaderStyle(formatButtonShowsNext: false),
    );
  }
}

class _EventCard extends ConsumerWidget {
  final CalendarEvent event;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _EventCard({
    required this.event,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color =
        _parseColor(event.color) ?? Theme.of(context).colorScheme.primary;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.35)
          : scheme.surfaceContainer,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        leading: selectionMode
            ? Checkbox(
                value: selected,
                onChanged: (_) => onTap(),
              )
            : Container(
                width: 4,
                height: 40,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
        title: Row(
          children: [
            Expanded(child: Text(event.title)),
            if (event.source == 'AI')
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(Icons.smart_toy, size: 16, color: scheme.tertiary),
              ),
          ],
        ),
        subtitle: Text([
          _timeLabel(),
          if (event.location != null && event.location!.isNotEmpty)
            event.location!,
        ].join(' · ')),
        trailing: selectionMode ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }

  String _timeLabel() {
    if (event.isAllDay) return '全天';
    final fmt = DateFormat('HH:mm');
    return '${fmt.format(event.localStart)} - ${fmt.format(event.localEnd)}';
  }

  Color? _parseColor(String? hex) {
    if (hex == null) return null;
    final value = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return value == null ? null : Color(0xFF000000 | value);
  }
}
