import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/core/utils/quick_add_parser.dart';

void main() {
  final now = DateTime(2026, 12, 14, 10);

  test('解析明天下午日程、标题和时长', () {
    final result = parseQuickAdd('明天下午 3 点写周报 1 小时', now: now);
    expect(result.isEvent, isTrue);
    expect(result.title, '写周报');
    expect(result.startLocal, DateTime(2026, 12, 15, 15));
    expect(result.endLocal, DateTime(2026, 12, 15, 16));
  });

  test('解析24小时制和分钟时长', () {
    final result = parseQuickAdd('后天 09:30 英语练习 45 分钟', now: now);
    expect(result.startLocal, DateTime(2026, 12, 16, 9, 30));
    expect(result.endLocal, DateTime(2026, 12, 16, 10, 15));
    expect(result.title, '英语练习');
  });

  test('普通内容保持为收集箱任务', () {
    final result = parseQuickAdd('购买牛奶和鸡蛋', now: now);
    expect(result.isEvent, isFalse);
    expect(result.title, '购买牛奶和鸡蛋');
  });
}
