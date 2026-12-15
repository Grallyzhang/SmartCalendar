import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/ai_chat/application/ai_controller.dart';

void main() {
  test('页面上下文包含选中日期、可见事项和今日记录', () {
    final context = AiRequestContext(
      surface: '今日',
      selectedDate: DateTime(2026, 12, 14, 18),
      visibleItems: const ['日程 ID=event-1：产品评审'],
      todayLogs: [
        TodayLogEntry(
          id: 'log-1',
          content: '临时确认上线细节',
          occurredAt: DateTime(2026, 12, 14, 16),
          updatedAt: DateTime(2026, 12, 14, 16),
          taskId: 'task-1',
        ),
      ],
    );

    final prompt = context.toPromptText();
    expect(prompt, contains('当前页面：今日'));
    expect(prompt, contains('当前选中日期：2026-12-14'));
    expect(prompt, contains('日程 ID=event-1：产品评审'));
    expect(prompt, contains('临时确认上线细节'));
    expect(prompt, contains('任务ID=task-1'));
  });

  test('超长上下文会限制在服务端允许范围内', () {
    final context = AiRequestContext(
      surface: '任务',
      visibleItems: List.generate(40, (index) => '任务：${'内容' * 500}'),
    );
    expect(context.toPromptText().length, lessThanOrEqualTo(11000));
  });
}
