import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/core/storage/local_db.dart';
import 'package:smart_calendar/core/utils/recurrence.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';

class ReviewState {
  final DailyReview? today;
  final bool loading;
  final bool applying;
  final String? error;
  final String? message;

  const ReviewState(
      {this.today,
      this.loading = false,
      this.applying = false,
      this.error,
      this.message});

  ReviewState copyWith({
    DailyReview? today,
    bool? loading,
    bool? applying,
    String? error,
    String? message,
  }) =>
      ReviewState(
        today: today ?? this.today,
        loading: loading ?? this.loading,
        applying: applying ?? this.applying,
        error: error,
        message: message,
      );
}

final reviewControllerProvider =
    NotifierProvider<ReviewController, ReviewState>(ReviewController.new);

class ReviewController extends Notifier<ReviewState> {
  @override
  ReviewState build() {
    Future.microtask(loadToday);
    return const ReviewState(loading: true);
  }

  String? get _userId => ref.read(authControllerProvider).user?.id;

  Future<void> loadToday() async {
    final userId = _userId;
    if (userId == null) return;
    state = state.copyWith(loading: true);
    final db = ref.read(localDbProvider);
    try {
      final response =
          await ref.read(apiClientProvider).dio.get('/reviews/today');
      final review =
          DailyReview.fromJson(response.data as Map<String, dynamic>);
      await db.upsertReviews(userId, [review]);
      await _notifyReview(userId, review);
      state = state.copyWith(today: review, loading: false);
    } catch (_) {
      final local =
          await LocalReviewGenerator.generate(db, userId, DateTime.now());
      await db.upsertReviews(userId, [local]);
      await _notifyReview(userId, local);
      state = state.copyWith(today: local, loading: false);
      try {
        final date = _dateLabel(local.localDate);
        final response = await ref.read(apiClientProvider).dio.put(
              '/reviews/$date',
              data: _clientPayload(local),
            );
        final uploaded =
            DailyReview.fromJson(response.data as Map<String, dynamic>);
        await db.upsertReviews(userId, [uploaded]);
        state = state.copyWith(today: uploaded, loading: false);
      } catch (_) {}
    }
  }

  Future<void> _notifyReview(String userId, DailyReview review) async {
    if (!Platform.isWindows) return;
    final key = 'review_notified_${userId}_${_dateLabel(review.localDate)}';
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(key) == true) return;
    ref.read(reminderServiceProvider).showDesktopNotification('今日回顾已生成',
        '计划 ${review.plannedCount} 项，完成 ${review.completedCount} 项，未完成 ${review.unfinishedCount} 项。');
    await preferences.setBool(key, true);
  }

  Future<bool> apply() async {
    final review = state.today;
    if (review == null || state.applying) return false;
    state = state.copyWith(applying: true);
    try {
      final date = _dateLabel(review.localDate);
      final response =
          await ref.read(apiClientProvider).dio.post('/reviews/$date/apply');
      final applied = response.data['applied'] == true;
      await ref.read(calendarControllerProvider.notifier).sync();
      state = state.copyWith(
          applying: false,
          message: applied ? '调整已应用，并保留撤销记录' : '没有可应用的调整，或已撤销过');
      return applied;
    } catch (error) {
      state =
          state.copyWith(applying: false, error: ApiClient.errorMessage(error));
      return false;
    }
  }

  Future<bool> undo() async {
    final review = state.today;
    if (review == null || state.applying) return false;
    state = state.copyWith(applying: true);
    try {
      final date = _dateLabel(review.localDate);
      final response =
          await ref.read(apiClientProvider).dio.post('/reviews/$date/undo');
      final undone = response.data['undone'] == true;
      await ref.read(calendarControllerProvider.notifier).sync();
      state = state.copyWith(
          applying: false, message: undone ? '本次调整已撤销' : '尚未应用调整');
      return undone;
    } catch (error) {
      state =
          state.copyWith(applying: false, error: ApiClient.errorMessage(error));
      return false;
    }
  }
}

class LocalReviewGenerator {
  static Future<DailyReview> generate(
      LocalDb db, String userId, DateTime now) async {
    final localNow = now.toLocal();
    final start = DateTime(localNow.year, localNow.month, localNow.day);
    final end = start.add(const Duration(days: 1));
    final events = expandEventsInRange(
        await db.eventsInRange(userId, start, end), start, end);
    final tasks = await db.allTasks(userId);
    final logs = await db.todayLogs(userId, localNow);
    final eventOutcomes = <String, bool>{};
    for (final log in logs) {
      if (log.eventId == null || eventOutcomes.containsKey(log.eventId)) {
        continue;
      }
      if (log.kind == TodayLogKind.eventCompleted) {
        eventOutcomes[log.eventId!] = true;
      } else if (log.kind == TodayLogKind.eventIncomplete) {
        eventOutcomes[log.eventId!] = false;
      }
    }
    final taskById = {for (final task in tasks) task.id: task};
    final linkedIds =
        events.map((event) => event.taskId).whereType<String>().toSet();
    final plannedTasks = tasks.where((task) {
      if (task.parentId != null ||
          task.isCancelled ||
          linkedIds.contains(task.id)) {
        return false;
      }
      final due = task.dueAt?.toLocal();
      return task.isInMyDayOn(localNow) ||
          (due != null && !due.isBefore(start) && due.isBefore(end));
    }).toList();

    var completed = 0;
    var estimated = 0;
    var actual = 0;
    var unfinished = 0;
    for (final event in events) {
      final duration = event.isAllDay
          ? 0
          : event.localEnd.difference(event.localStart).inMinutes;
      estimated += duration;
      final done = eventOutcomes[event.id] ??
          (event.taskId != null && taskById[event.taskId]?.isDone == true);
      if (done) {
        completed += 1;
        actual += duration;
      } else {
        unfinished += 1;
      }
    }
    for (final task in plannedTasks) {
      estimated += task.estimatedMinutes ?? 0;
      if (task.isDone) {
        completed += 1;
      } else {
        unfinished += 1;
      }
    }
    final first = plannedTasks.where((task) => !task.isDone).firstOrNull;
    final advice = unfinished == 0
        ? '今日计划均已完成。离线基础版已保存，联网后会自动同步。'
        : '今日还有 $unfinished 项未完成。离线基础版不自动调整日程，联网后可查看云端排期建议。';
    return DailyReview(
      id: 'local_${userId}_${_dateLabel(start)}',
      localDate: start.toUtc(),
      plannedCount: events.length + plannedTasks.length,
      completedCount: completed,
      unfinishedCount: unfinished,
      estimatedMinutes: estimated,
      actualMinutes: actual,
      nextDayFirstTask: first?.title,
      advice: advice,
      source: 'CLIENT_LOCAL',
      generatedAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );
  }
}

Map<String, dynamic> _clientPayload(DailyReview review) => {
      'localDate': _dateLabel(review.localDate),
      'plannedCount': review.plannedCount,
      'completedCount': review.completedCount,
      'unfinishedCount': review.unfinishedCount,
      'deferredCount': review.deferredCount,
      'estimatedMinutes': review.estimatedMinutes,
      'actualMinutes': review.actualMinutes,
      'actualTimeBasis': review.actualTimeBasis,
      'nextDayFirstTask': review.nextDayFirstTask,
      'advice': review.advice,
      'suggestions': review.suggestions,
      'generatedAt': review.generatedAt.toIso8601String(),
    };

String _dateLabel(DateTime value) {
  final local = value.toLocal();
  return '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}
