class QuickAddResult {
  final String title;
  final DateTime? startLocal;
  final DateTime? endLocal;
  final DateTime? dueAt;

  const QuickAddResult({
    required this.title,
    this.startLocal,
    this.endLocal,
    this.dueAt,
  });

  bool get isEvent => startLocal != null && endLocal != null;
}

QuickAddResult parseQuickAdd(String input, {DateTime? now}) {
  final current = now ?? DateTime.now();
  var title = input.trim();
  var date = DateTime(current.year, current.month, current.day);

  final relativeDate = RegExp(r'后天|明天|今天').firstMatch(title);
  if (relativeDate != null) {
    final days = switch (relativeDate.group(0)) {
      '明天' => 1,
      '后天' => 2,
      _ => 0,
    };
    date = date.add(Duration(days: days));
    title = title.replaceFirst(relativeDate.group(0)!, '');
  } else {
    final monthDay = RegExp(r'(\d{1,2})月(\d{1,2})[日号]?').firstMatch(title);
    if (monthDay != null) {
      date = DateTime(current.year, int.parse(monthDay.group(1)!),
          int.parse(monthDay.group(2)!));
      if (date.isBefore(DateTime(current.year, current.month, current.day))) {
        date = DateTime(current.year + 1, date.month, date.day);
      }
      title = title.replaceFirst(monthDay.group(0)!, '');
    }
  }

  final time = RegExp(r'(上午|中午|下午|晚上)?\s*(\d{1,2})(?:\s*[:：点]\s*(\d{1,2})?分?)')
      .firstMatch(title);
  if (time == null) {
    return QuickAddResult(title: input.trim());
  }

  var hour = int.parse(time.group(2)!);
  final minute = int.tryParse(time.group(3) ?? '') ?? 0;
  final period = time.group(1);
  if ((period == '下午' || period == '晚上') && hour < 12) hour += 12;
  if (period == '中午' && hour < 12) hour += 12;
  if (hour > 23 || minute > 59) {
    return QuickAddResult(title: input.trim());
  }

  var durationMinutes = 60;
  final duration = RegExp(r'(\d+(?:\.\d+)?)\s*(小时|分钟)').firstMatch(title);
  if (duration != null) {
    final amount = double.parse(duration.group(1)!);
    durationMinutes = (amount * (duration.group(2) == '小时' ? 60 : 1)).round();
    title = title.replaceFirst(duration.group(0)!, '');
  }
  title = title.replaceFirst(time.group(0)!, '');
  title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) title = '新建日程';

  final start = DateTime(date.year, date.month, date.day, hour, minute);
  return QuickAddResult(
    title: title,
    startLocal: start,
    endLocal: start.add(Duration(minutes: durationMinutes)),
  );
}
