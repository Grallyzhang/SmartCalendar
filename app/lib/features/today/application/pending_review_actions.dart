import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/notifications/reminder_service.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';
import 'package:smart_calendar/features/today/application/today_logs_controller.dart';

final pendingReviewActionsProvider = Provider(PendingReviewActions.new);

class PendingReviewActions {
  PendingReviewActions(this._ref);

  final Ref _ref;

  Future<bool> handle(
    PendingReview review,
    ReviewNotificationAction action,
  ) =>
      switch (action) {
        ReviewNotificationAction.completed => complete(review),
        ReviewNotificationAction.incomplete => incomplete(review),
        ReviewNotificationAction.later => later(review),
      };

  Future<bool> complete(PendingReview review) async {
    final event = review.event;
    if (event.taskId != null) {
      final tasks = _ref.read(tasksControllerProvider).tasks;
      for (final task in tasks) {
        if (task.id == event.taskId && !task.isDone) {
          final succeeded = await _ref
              .read(tasksControllerProvider.notifier)
              .toggleDone(task);
          if (!succeeded) return false;
          break;
        }
      }
    }
    final logged = await _ref
        .read(todayLogsControllerProvider.notifier)
        .recordEvent(event, true);
    if (!logged) return false;
    await _ref.read(reminderServiceProvider).resolveReview(review.key);
    return true;
  }

  Future<bool> incomplete(PendingReview review) async {
    final logged = await _ref
        .read(todayLogsControllerProvider.notifier)
        .recordEvent(review.event, false);
    if (!logged) return false;
    await _ref.read(reminderServiceProvider).resolveReview(review.key);
    return true;
  }

  Future<bool> later(PendingReview review) async {
    await _ref.read(reminderServiceProvider).dismissReview(review.key);
    return true;
  }
}
