import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/core/settings/windows_settings.dart';
import 'package:smart_calendar/core/utils/recurrence.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

class CalendarState {
  final DateTime focusedDay;
  final DateTime selectedDay;
  final CalendarFormat format;
  final List<CalendarEvent> monthEvents;
  final bool loading;
  final bool syncing;
  final String? error;

  CalendarState({
    DateTime? focusedDay,
    DateTime? selectedDay,
    this.format = CalendarFormat.month,
    this.monthEvents = const [],
    this.loading = false,
    this.syncing = false,
    this.error,
  })  : focusedDay = focusedDay ?? DateTime.now(),
        selectedDay = selectedDay ?? DateTime.now();

  List<CalendarEvent> get selectedDayEvents {
    final day = selectedDay;
    return monthEvents.where((e) {
      if (e.isAllDay) {
        final start =
            DateTime(e.localStart.year, e.localStart.month, e.localStart.day);
        final end = DateTime(e.localEnd.year, e.localEnd.month, e.localEnd.day);
        final target = DateTime(day.year, day.month, day.day);
        return !target.isBefore(start) && target.isBefore(end);
      }
      return isSameDay(e.localStart, day) ||
          (e.localEnd.isAfter(DateTime(day.year, day.month, day.day)) &&
              e.localStart.isBefore(DateTime(day.year, day.month, day.day)
                  .add(const Duration(days: 1))));
    }).toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
  }

  List<CalendarEvent> eventsForDay(DateTime day) {
    return monthEvents.where((e) {
      final start = e.localStart;
      final end = e.localEnd;
      final dayStart = DateTime(day.year, day.month, day.day);
      return start.isBefore(dayStart.add(const Duration(days: 1))) &&
          end.isAfter(dayStart);
    }).toList();
  }

  CalendarState copyWith({
    DateTime? focusedDay,
    DateTime? selectedDay,
    CalendarFormat? format,
    List<CalendarEvent>? monthEvents,
    bool? loading,
    bool? syncing,
    String? error,
    bool clearError = false,
  }) =>
      CalendarState(
        focusedDay: focusedDay ?? this.focusedDay,
        selectedDay: selectedDay ?? this.selectedDay,
        format: format ?? this.format,
        monthEvents: monthEvents ?? this.monthEvents,
        loading: loading ?? this.loading,
        syncing: syncing ?? this.syncing,
        error: clearError ? null : (error ?? this.error),
      );
}

final calendarControllerProvider =
    NotifierProvider<CalendarController, CalendarState>(
  CalendarController.new,
);

class CalendarController extends Notifier<CalendarState> {
  @override
  CalendarState build() {
    Future.microtask(reload);
    return CalendarState();
  }

  String? get _userId => ref.read(authControllerProvider).user?.id;

  /// 从本地缓存加载当前月（前后各扩 45 天，覆盖周视图跨界）
  Future<void> reload() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final start = DateTime(state.focusedDay.year, state.focusedDay.month, 1)
          .subtract(const Duration(days: 45));
      final end = DateTime(state.focusedDay.year, state.focusedDay.month + 1, 1)
          .add(const Duration(days: 45));
      final events =
          await ref.read(localDbProvider).eventsInRange(userId, start, end);
      state = state.copyWith(
          monthEvents: expandEventsInRange(events, start, end), loading: false);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> sync() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(syncing: true, clearError: true);
    try {
      await ref.read(syncServiceProvider).syncAll(userId);
      await reload();
      await _rescheduleReminders();
      ref.read(tasksControllerProvider.notifier).reload();
      state = state.copyWith(syncing: false);
    } catch (e) {
      state = state.copyWith(syncing: false, error: ApiClient.errorMessage(e));
    }
  }

  void selectDay(DateTime day) {
    state = state.copyWith(selectedDay: day, focusedDay: day);
  }

  Future<void> changeFocusedDay(DateTime day) async {
    state = state.copyWith(focusedDay: day);
    await reload();
  }

  void changeFormat(CalendarFormat format) {
    state = state.copyWith(format: format);
  }

  Future<bool> saveEvent({
    String? id,
    required String title,
    String? description,
    String? location,
    required DateTime startLocal,
    required DateTime endLocal,
    required bool isAllDay,
    String? color,
    List<int> reminderMinutes = const [],
    String? recurrenceRule,
  }) async {
    final userId = _userId;
    if (userId == null) return false;
    CalendarEvent? previousEvent;
    if (id != null) {
      for (final event in state.monthEvents) {
        if (event.id == id) {
          previousEvent = event;
          break;
        }
      }
    }
    final payload = {
      'title': title,
      'description': description,
      'location': location,
      'startAt': startLocal.toUtc().toIso8601String(),
      'endAt': endLocal.toUtc().toIso8601String(),
      'isAllDay': isAllDay,
      'color': color,
      'reminderMinutes': reminderMinutes,
      'recurrenceRule': recurrenceRule,
    };
    try {
      final response = id == null
          ? await ref.read(apiClientProvider).dio.post('/events', data: payload)
          : await ref
              .read(apiClientProvider)
              .dio
              .patch('/events/$id', data: payload);
      final event = CalendarEvent.fromJson(
          response.data['event'] as Map<String, dynamic>);
      await ref.read(localDbProvider).upsertEvents(userId, [event]);
      if (previousEvent != null && previousEvent.endAt != event.endAt) {
        await ref.read(reminderServiceProvider).resolveEventReviews(event.id);
      }
      await reload();
      await _rescheduleReminders();
      return true;
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> batchUpdateEvents({
    required List<String> ids,
    bool updateLocation = false,
    String? location,
    bool updateColor = false,
    String? color,
    List<int>? reminderMinutes,
  }) async {
    final userId = _userId;
    if (userId == null || ids.isEmpty) return false;
    final payload = <String, dynamic>{
      if (updateLocation) 'location': location,
      if (updateColor) 'color': color,
      if (reminderMinutes != null) 'reminderMinutes': reminderMinutes,
    };
    if (payload.isEmpty) return true;
    try {
      final events = <CalendarEvent>[];
      for (final id in ids) {
        final response = await ref
            .read(apiClientProvider)
            .dio
            .patch('/events/$id', data: payload);
        events.add(CalendarEvent.fromJson(
            response.data['event'] as Map<String, dynamic>));
      }
      await ref.read(localDbProvider).upsertEvents(userId, events);
      await reload();
      await _rescheduleReminders();
      return true;
    } catch (e) {
      await sync();
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<bool> deleteEvent(String id) => deleteEvents([id]);

  Future<bool> deleteEvents(List<String> ids) async {
    final userId = _userId;
    if (userId == null || ids.isEmpty) return false;
    try {
      for (final id in ids) {
        await ref.read(apiClientProvider).dio.delete('/events/$id');
        await ref.read(reminderServiceProvider).resolveEventReviews(id);
      }
      await sync();
      return true;
    } catch (e) {
      await sync();
      state = state.copyWith(error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<void> _rescheduleReminders() async {
    final userId = _userId;
    if (userId == null) return;
    final start = DateTime.now().subtract(const Duration(days: 1));
    final end = DateTime.now().add(const Duration(days: 60));
    final events =
        await ref.read(localDbProvider).eventsInRange(userId, start, end);
    await ref
        .read(reminderServiceProvider)
        .rescheduleAll(expandEventsInRange(events, start, end));
    await ref
        .read(waterReminderServiceProvider)
        .configure(ref.read(windowsSettingsProvider));
  }
}
