import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

class TodayOverview {
  final DateTime now;
  final List<CalendarEvent> todayEvents;
  final List<CalendarEvent> currentEvents;
  final CalendarEvent? currentEvent;
  final TaskItem? currentTask;
  final CalendarEvent? nextEvent;
  final List<TaskItem> dueTasks;
  final List<TaskItem> overdueTasks;
  final List<TaskItem> unscheduledTasks;
  final double currentProgress;
  final Duration currentRemaining;

  const TodayOverview({
    required this.now,
    required this.todayEvents,
    required this.currentEvents,
    required this.currentEvent,
    required this.currentTask,
    required this.nextEvent,
    required this.dueTasks,
    required this.overdueTasks,
    required this.unscheduledTasks,
    required this.currentProgress,
    required this.currentRemaining,
  });

  factory TodayOverview.resolve({
    required List<CalendarEvent> events,
    required List<TaskItem> tasks,
    required DateTime now,
    String? selectedEventId,
  }) {
    final localNow = now.toLocal();
    final dayStart = DateTime(localNow.year, localNow.month, localNow.day);
    final dayEnd = DateTime(localNow.year, localNow.month, localNow.day + 1);
    final visibleEvents = events.where((event) => !event.isDeleted).toList();

    final todayEvents = visibleEvents.where((event) {
      return event.localStart.isBefore(dayEnd) &&
          event.localEnd.isAfter(dayStart);
    }).toList()
      ..sort((a, b) {
        if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
        return a.localStart.compareTo(b.localStart);
      });

    final currentEvents = todayEvents.where((event) {
      return !event.isAllDay &&
          !event.localStart.isAfter(localNow) &&
          event.localEnd.isAfter(localNow);
    }).toList();

    CalendarEvent? currentEvent;
    if (selectedEventId != null) {
      for (final event in currentEvents) {
        if (event.id == selectedEventId) {
          currentEvent = event;
          break;
        }
      }
    }
    if (currentEvent == null && currentEvents.isNotEmpty) {
      currentEvent = currentEvents.first;
    }
    TaskItem? currentTask;
    for (final task in tasks) {
      if (task.id == currentEvent?.taskId && !task.isDeleted) {
        currentTask = task;
        break;
      }
    }

    final futureEvents = visibleEvents.where((event) {
      return !event.isAllDay && event.localStart.isAfter(localNow);
    }).toList()
      ..sort((a, b) => a.localStart.compareTo(b.localStart));
    final nextEvent = futureEvents.isEmpty ? null : futureEvents.first;

    final activeRootTasks = tasks.where((task) {
      return !task.isDeleted && !task.isDone && task.parentId == null;
    }).toList();

    final dueTasks = activeRootTasks.where((task) {
      final dueAt = task.dueAt?.toLocal();
      final isDueToday =
          dueAt != null && !dueAt.isBefore(dayStart) && dueAt.isBefore(dayEnd);
      final addedToMyDay = task.isInMyDayOn(localNow) &&
          (dueAt == null || !dueAt.isBefore(dayStart));
      return isDueToday || (addedToMyDay && dueAt != null);
    }).toList();
    final overdueTasks = activeRootTasks.where((task) {
      final dueAt = task.dueAt?.toLocal();
      return dueAt != null && dueAt.isBefore(dayStart);
    }).toList();
    final unscheduledTasks = activeRootTasks
        .where((task) => task.dueAt == null && task.isInMyDayOn(localNow))
        .toList();

    final sortedDueTasks = _stableSortTasks(dueTasks, _compareScheduledTasks);
    final sortedOverdueTasks =
        _stableSortTasks(overdueTasks, _compareScheduledTasks);
    final sortedUnscheduledTasks = _stableSortTasks(unscheduledTasks, (a, b) {
      final priorityComparison = b.priority.compareTo(a.priority);
      if (priorityComparison != 0) return priorityComparison;
      return a.updatedAt.compareTo(b.updatedAt);
    });

    var currentProgress = 0.0;
    var currentRemaining = Duration.zero;
    if (currentEvent != null) {
      final totalMicroseconds = currentEvent.localEnd
          .difference(currentEvent.localStart)
          .inMicroseconds;
      if (totalMicroseconds > 0) {
        final elapsedMicroseconds =
            localNow.difference(currentEvent.localStart).inMicroseconds;
        currentProgress = (elapsedMicroseconds / totalMicroseconds)
            .clamp(0.0, 1.0)
            .toDouble();
      }
      currentRemaining = currentEvent.localEnd.difference(localNow);
    }

    return TodayOverview(
      now: localNow,
      todayEvents: todayEvents,
      currentEvents: currentEvents,
      currentEvent: currentEvent,
      currentTask: currentTask,
      nextEvent: nextEvent,
      dueTasks: sortedDueTasks,
      overdueTasks: sortedOverdueTasks,
      unscheduledTasks: sortedUnscheduledTasks,
      currentProgress: currentProgress,
      currentRemaining: currentRemaining,
    );
  }
}

int _compareScheduledTasks(TaskItem a, TaskItem b) {
  final priorityComparison = b.priority.compareTo(a.priority);
  if (priorityComparison != 0) return priorityComparison;
  final aDate = a.dueAt ?? a.myDayDate;
  final bDate = b.dueAt ?? b.myDayDate;
  if (aDate == null && bDate != null) return 1;
  if (aDate != null && bDate == null) return -1;
  final dueComparison = aDate == null || bDate == null
      ? 0
      : aDate.toLocal().compareTo(bDate.toLocal());
  if (dueComparison != 0) return dueComparison;
  return a.updatedAt.compareTo(b.updatedAt);
}

List<TaskItem> _stableSortTasks(
  List<TaskItem> tasks,
  int Function(TaskItem a, TaskItem b) compare,
) {
  final indexedTasks = tasks.asMap().entries.toList();
  indexedTasks.sort((a, b) {
    final comparison = compare(a.value, b.value);
    return comparison != 0 ? comparison : a.key.compareTo(b.key);
  });
  return indexedTasks.map((entry) => entry.value).toList();
}

final todayControllerProvider =
    NotifierProvider<TodayController, String?>(TodayController.new);

class TodayController extends Notifier<String?> {
  @override
  String? build() => null;

  void selectCurrentEvent(String? eventId) {
    state = eventId;
  }
}

final todayClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream<DateTime>.periodic(
      const Duration(seconds: 30), (_) => DateTime.now());
});

final todayOverviewProvider = Provider<TodayOverview>((ref) {
  final calendarState = ref.watch(calendarControllerProvider);
  final tasksState = ref.watch(tasksControllerProvider);
  final now = ref.watch(todayClockProvider).valueOrNull ?? DateTime.now();
  final selectedEventId = ref.watch(todayControllerProvider);

  return TodayOverview.resolve(
    events: calendarState.monthEvents,
    tasks: tasksState.tasks,
    now: now,
    selectedEventId: selectedEventId,
  );
});
