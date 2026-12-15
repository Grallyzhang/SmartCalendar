import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/core/notifications/reminder_service.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/calendar/presentation/event_edit_page.dart';
import 'package:smart_calendar/features/today/application/pending_review_actions.dart';

Future<void> showPendingReviewDialog(
  BuildContext context,
  WidgetRef ref,
  PendingReview review,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) =>
        _PendingReviewDialog(review: review, parentContext: context),
  );
  await ref.read(reminderServiceProvider).dismissReview(review.key);
}

class _PendingReviewDialog extends ConsumerStatefulWidget {
  final PendingReview review;
  final BuildContext parentContext;
  const _PendingReviewDialog(
      {required this.review, required this.parentContext});

  @override
  ConsumerState<_PendingReviewDialog> createState() =>
      _PendingReviewDialogState();
}

class _PendingReviewDialogState extends ConsumerState<_PendingReviewDialog> {
  bool _busy = false;

  Future<void> _complete() async {
    if (_busy) return;
    setState(() => _busy = true);
    final succeeded =
        await ref.read(pendingReviewActionsProvider).complete(widget.review);
    if (!mounted) return;
    setState(() => _busy = false);
    if (succeeded) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存确认结果失败，请稍后重试')),
      );
    }
  }

  Future<void> _incomplete() async {
    if (_busy) return;
    setState(() => _busy = true);
    await ref.read(pendingReviewActionsProvider).incomplete(widget.review);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _later() async {
    if (_busy) return;
    await ref.read(pendingReviewActionsProvider).later(widget.review);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _extend(int minutes) async {
    if (_busy) return;
    setState(() => _busy = true);
    final event = widget.review.event;
    final succeeded =
        await ref.read(calendarControllerProvider.notifier).saveEvent(
              id: event.id,
              title: event.title,
              description: event.description,
              location: event.location,
              startLocal: event.localStart,
              endLocal: event.localEnd.add(Duration(minutes: minutes)),
              isAllDay: event.isAllDay,
              color: event.color,
              reminderMinutes: event.reminderMinutes,
            );
    if (succeeded) {
      await ref.read(reminderServiceProvider).resolveReview(widget.review.key);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (succeeded) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('延长日程失败，请稍后重试')),
      );
    }
  }

  void _reschedule() {
    final event = widget.review.event;
    Navigator.of(context).pop();
    Future.microtask(() {
      if (widget.parentContext.mounted) {
        showEventEditor(widget.parentContext, event);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.review.event;
    return AlertDialog(
      title: const Text('日程已结束，完成了吗？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(event.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '${DateFormat('M月d日 HH:mm').format(event.localStart)}–${DateFormat('HH:mm').format(event.localEnd)}',
          ),
          const SizedBox(height: 18),
          const Text('需要更多时间，可以直接延长本次日程：'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [10, 15, 30]
                .map((minutes) => OutlinedButton(
                      onPressed: _busy ? null : () => _extend(minutes),
                      child: Text('延长 $minutes 分钟'),
                    ))
                .toList(),
          ),
          TextButton.icon(
            onPressed: _busy ? null : _reschedule,
            icon: const Icon(Icons.edit_calendar_outlined),
            label: const Text('重新排期'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _incomplete,
          child: const Text('未完成'),
        ),
        TextButton(
          onPressed: _busy ? null : _later,
          child: const Text('稍后确认'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _complete,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: const Text('已完成'),
        ),
      ],
    );
  }
}
