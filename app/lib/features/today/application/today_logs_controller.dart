import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';

class TodayLogsState {
  final List<TodayLogEntry> entries;
  final bool loading;
  final String? error;

  const TodayLogsState({
    this.entries = const [],
    this.loading = false,
    this.error,
  });

  TodayLogsState copyWith({
    List<TodayLogEntry>? entries,
    bool? loading,
    String? error,
    bool clearError = false,
  }) =>
      TodayLogsState(
        entries: entries ?? this.entries,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
      );
}

final todayLogsControllerProvider =
    NotifierProvider<TodayLogsController, TodayLogsState>(
  TodayLogsController.new,
);

class TodayLogsController extends Notifier<TodayLogsState> {
  static const _uuid = Uuid();

  @override
  TodayLogsState build() {
    Future.microtask(loadToday);
    return const TodayLogsState(loading: true);
  }

  String? get _userId => ref.read(authControllerProvider).user?.id;

  Future<void> loadToday() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final entries =
          await ref.read(localDbProvider).todayLogs(userId, DateTime.now());
      state = TodayLogsState(entries: entries);
    } catch (error) {
      state = state.copyWith(loading: false, error: error.toString());
    }
  }

  Future<bool> saveNote({
    TodayLogEntry? existing,
    required String content,
    required DateTime occurredAt,
    String? eventId,
    String? taskId,
  }) async {
    final userId = _userId;
    final text = content.trim();
    if (userId == null || text.isEmpty) return false;
    final entry = TodayLogEntry(
      id: existing?.id ?? _uuid.v4(),
      content: text,
      occurredAt: occurredAt,
      updatedAt: DateTime.now(),
      kind: existing?.kind ?? TodayLogKind.note,
      eventId: eventId,
      taskId: taskId,
    );
    return _save(userId, entry);
  }

  Future<bool> recordEvent(CalendarEvent event, bool completed) async {
    final userId = _userId;
    if (userId == null) return false;
    return _save(
      userId,
      TodayLogEntry(
        id: _uuid.v4(),
        content: '${completed ? '完成日程' : '日程未完成'}：${event.title}',
        occurredAt: DateTime.now(),
        updatedAt: DateTime.now(),
        kind: completed
            ? TodayLogKind.eventCompleted
            : TodayLogKind.eventIncomplete,
        eventId: event.id,
        taskId: event.taskId,
      ),
    );
  }

  Future<void> recordTaskCompleted(TaskItem task) async {
    final userId = _userId;
    if (userId == null) return;
    await _save(
      userId,
      TodayLogEntry(
        id: _uuid.v4(),
        content: '完成任务：${task.title}',
        occurredAt: DateTime.now(),
        updatedAt: DateTime.now(),
        kind: TodayLogKind.taskCompleted,
        taskId: task.id,
      ),
    );
  }

  Future<bool> _save(String userId, TodayLogEntry entry) async {
    try {
      await ref.read(localDbProvider).upsertTodayLog(userId, entry);
      await loadToday();
      return true;
    } catch (error) {
      state = state.copyWith(error: error.toString());
      return false;
    }
  }

  Future<bool> delete(String id) async {
    final userId = _userId;
    if (userId == null) return false;
    try {
      await ref.read(localDbProvider).deleteTodayLog(userId, id);
      await loadToday();
      return true;
    } catch (error) {
      state = state.copyWith(error: error.toString());
      return false;
    }
  }
}
