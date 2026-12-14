import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'event_edit_page.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key});

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(calendarControllerProvider);
    final controller = ref.read(calendarControllerProvider.notifier);

    ref.listen(calendarControllerProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next.error!)));
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('日历'),
        actions: [
          if (state.syncing)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            IconButton(
              icon: const Icon(Icons.sync),
              tooltip: '同步',
              onPressed: controller.sync,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: controller.sync,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: TableCalendar<CalendarEvent>(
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
                onDaySelected: (selected, focused) => controller.selectDay(selected),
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
              ),
            ),
            const SliverToBoxAdapter(child: Divider()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  DateFormat('M月d日 EEEE', 'zh_CN').format(state.selectedDay),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            if (state.selectedDayEvents.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text('这一天没有日程', style: Theme.of(context).textTheme.bodyLarge),
                ),
              )
            else
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _EventCard(event: state.selectedDayEvents[index]),
                  childCount: state.selectedDayEvents.length,
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(context, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  void _openEditor(BuildContext context, CalendarEvent? event) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventEditPage(event: event)));
  }
}

class _EventCard extends ConsumerWidget {
  final CalendarEvent event;
  const _EventCard({required this.event});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = _parseColor(event.color) ?? Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: Container(width: 4, height: 40, color: color),
        title: Row(
          children: [
            Expanded(child: Text(event.title)),
            if (event.source == 'AI')
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(Icons.smart_toy, size: 16, color: Theme.of(context).colorScheme.tertiary),
              ),
          ],
        ),
        subtitle: Text([
          _timeLabel(),
          if (event.location != null && event.location!.isNotEmpty) event.location!,
        ].join(' · ')),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => EventEditPage(event: event)),
        ),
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
