import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/review/application/review_controller.dart';

class DailyReviewCard extends ConsumerWidget {
  const DailyReviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(reviewControllerProvider);
    final user = ref.watch(authControllerProvider).user;
    final review = state.today;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_stories_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Text('自动每日回顾', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                if (state.loading)
                  const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                else
                  IconButton(
                    tooltip: '刷新回顾',
                    onPressed: () =>
                        ref.read(reviewControllerProvider.notifier).loadToday(),
                    icon: const Icon(Icons.refresh, size: 19),
                  ),
              ],
            ),
            Text(
              review == null
                  ? '正在汇总今日执行情况'
                  : review.source == 'CLIENT_LOCAL'
                      ? '离线基础版 · 联网后同步'
                      : review.source == 'AI'
                          ? '云端 AI 回顾'
                          : '云端规则回顾 · 无需大模型',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (review != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _Metric(label: '计划', value: review.plannedCount),
                  _Metric(label: '完成', value: review.completedCount),
                  _Metric(label: '未完成', value: review.unfinishedCount),
                  _Metric(label: '延期', value: review.deferredCount),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                  '预计 ${review.estimatedMinutes} 分钟 · 实际 ${review.actualMinutes} 分钟'),
              if (review.nextDayFirstTask != null) ...[
                const SizedBox(height: 8),
                Text('明天第一件事：${review.nextDayFirstTask}'),
              ],
              const SizedBox(height: 12),
              Text(review.advice),
              if (review.aiSummary != null) ...[
                const SizedBox(height: 8),
                Text(review.aiSummary!),
              ],
              if (review.suggestions.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...review.suggestions.map((raw) {
                  final suggestion = (raw as Map).cast<String, dynamic>();
                  final start =
                      DateTime.tryParse(suggestion['startAt'] as String? ?? '')
                          ?.toLocal();
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('建议：${suggestion['title']}'),
                        if (start != null)
                          Text(DateFormat('M月d日 HH:mm').format(start)),
                        Text(suggestion['reason'] as String? ?? ''),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
                Text(
                  user?.aiAutoAdjust == true
                      ? '已开启 AI 自动调整；应用后仍保留 before/after 记录，可撤销。'
                      : '默认仅建议，不修改未来日程。可在设置中开启 AI 自动调整。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: state.applying || user?.aiAutoAdjust != true
                          ? null
                          : () => ref
                              .read(reviewControllerProvider.notifier)
                              .apply(),
                      icon: const Icon(Icons.schedule, size: 17),
                      label: const Text('应用建议'),
                    ),
                    OutlinedButton.icon(
                      onPressed: state.applying
                          ? null
                          : () => ref
                              .read(reviewControllerProvider.notifier)
                              .undo(),
                      icon: const Icon(Icons.undo, size: 17),
                      label: const Text('撤销调整'),
                    ),
                  ],
                ),
              ],
            ],
            if (state.message != null) ...[
              const SizedBox(height: 8),
              Text(state.message!, style: TextStyle(color: scheme.primary)),
            ],
            if (state.error != null) ...[
              const SizedBox(height: 8),
              Text(state.error!, style: TextStyle(color: scheme.error)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final int value;
  const _Metric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$value',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
