import 'dart:convert';

/// 数据模型：与服务端 JSON 对应，时间字段均为 UTC ISO 字符串。
class CalendarEvent {
  final String id;
  final String? taskId;
  final String title;
  final String? description;
  final String? location;
  final DateTime startAt; // UTC
  final DateTime endAt; // UTC，排他边界
  final bool isAllDay;
  final String timeZone;
  final String? color;
  final List<int> reminderMinutes;
  final String source;
  final String? recurrenceRule;
  final DateTime? instanceStartAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const CalendarEvent({
    required this.id,
    this.taskId,
    required this.title,
    this.description,
    this.location,
    required this.startAt,
    required this.endAt,
    required this.isAllDay,
    required this.timeZone,
    this.color,
    this.reminderMinutes = const [],
    this.source = 'MANUAL',
    this.recurrenceRule,
    this.instanceStartAt,
    required this.updatedAt,
    this.deletedAt,
  });

  DateTime get localStart => startAt.toLocal();
  DateTime get localEnd => endAt.toLocal();
  bool get isDeleted => deletedAt != null;

  factory CalendarEvent.fromJson(Map<String, dynamic> json) => CalendarEvent(
        id: json['id'] as String,
        taskId: json['taskId'] as String?,
        title: json['title'] as String,
        description: json['description'] as String?,
        location: json['location'] as String?,
        startAt: DateTime.parse(json['startAt'] as String),
        endAt: DateTime.parse(json['endAt'] as String),
        isAllDay: json['isAllDay'] as bool? ?? false,
        timeZone: json['timeZone'] as String? ?? 'Asia/Shanghai',
        color: json['color'] as String?,
        reminderMinutes: _parseReminderMinutes(json['reminderMinutes']),
        source: json['source'] as String? ?? 'MANUAL',
        recurrenceRule: json['recurrenceRule'] as String?,
        instanceStartAt: _parseDate(json['instanceStartAt']),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] == null
            ? null
            : DateTime.parse(json['deletedAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'taskId': taskId,
        'title': title,
        'description': description,
        'location': location,
        'startAt': startAt.toIso8601String(),
        'endAt': endAt.toIso8601String(),
        'isAllDay': isAllDay,
        'timeZone': timeZone,
        'color': color,
        'reminderMinutes': reminderMinutes,
        'source': source,
        'recurrenceRule': recurrenceRule,
        'instanceStartAt': instanceStartAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };

  CalendarEvent asOccurrence(DateTime start, DateTime end) => CalendarEvent(
        id: id,
        taskId: taskId,
        title: title,
        description: description,
        location: location,
        startAt: start,
        endAt: end,
        isAllDay: isAllDay,
        timeZone: timeZone,
        color: color,
        reminderMinutes: reminderMinutes,
        source: source,
        recurrenceRule: recurrenceRule,
        instanceStartAt: start,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
      );
}

List<int> _parseReminderMinutes(dynamic value) {
  if (value is List<dynamic>) return value.cast<int>();
  if (value is String) {
    try {
      return (jsonDecode(value) as List<dynamic>).cast<int>();
    } catch (_) {
      return const [];
    }
  }
  return const [];
}

class TaskList {
  final String id;
  final String name;
  final String? icon;
  final String? color;
  final int sortOrder;
  final DateTime? archivedAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const TaskList({
    required this.id,
    required this.name,
    this.icon,
    this.color,
    this.sortOrder = 0,
    this.archivedAt,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isArchived => archivedAt != null;
  bool get isDeleted => deletedAt != null;

  factory TaskList.fromJson(Map<String, dynamic> json) => TaskList(
        id: json['id'] as String,
        name: json['name'] as String,
        icon: json['icon'] as String?,
        color: json['color'] as String?,
        sortOrder: json['sortOrder'] as int? ?? 0,
        archivedAt: _parseDate(json['archivedAt']),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: _parseDate(json['deletedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'color': color,
        'sortOrder': sortOrder,
        'archivedAt': archivedAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
}

class Tag {
  final String id;
  final String name;
  final String? color;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const Tag({
    required this.id,
    required this.name,
    this.color,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  factory Tag.fromJson(Map<String, dynamic> json) => Tag(
        id: json['id'] as String,
        name: json['name'] as String,
        color: json['color'] as String?,
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: _parseDate(json['deletedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
}

class TaskTag {
  final String id;
  final String taskId;
  final String tagId;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const TaskTag({
    required this.id,
    required this.taskId,
    required this.tagId,
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  factory TaskTag.fromJson(Map<String, dynamic> json) => TaskTag(
        id: json['id'] as String,
        taskId: json['taskId'] as String,
        tagId: json['tagId'] as String,
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: _parseDate(json['deletedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'taskId': taskId,
        'tagId': tagId,
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
}

DateTime? _parseDate(dynamic value) =>
    value == null ? null : DateTime.parse(value as String);

class TaskItem {
  final String id;
  final String? parentId;
  final String title;
  final String? notes;
  final String status; // TODO / IN_PROGRESS / DONE / CANCELLED
  final int priority;
  final DateTime? dueAt;
  final DateTime? myDayDate;
  final int? estimatedMinutes;
  final String? listId;
  final int sortOrder;
  final List<String> tagIds;
  final String source;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const TaskItem({
    required this.id,
    this.parentId,
    required this.title,
    this.notes,
    this.status = 'TODO',
    this.priority = 0,
    this.dueAt,
    this.myDayDate,
    this.estimatedMinutes,
    this.listId,
    this.sortOrder = 0,
    this.tagIds = const [],
    this.source = 'MANUAL',
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDone => status == 'DONE';
  bool get isCancelled => status == 'CANCELLED';
  bool get isDeleted => deletedAt != null;

  bool isInMyDayOn(DateTime day) {
    final myDay = myDayDate?.toLocal();
    final localDay = day.toLocal();
    return myDay != null &&
        myDay.year == localDay.year &&
        myDay.month == localDay.month &&
        myDay.day == localDay.day;
  }

  TaskItem withTagIds(List<String> ids) => TaskItem(
        id: id,
        parentId: parentId,
        title: title,
        notes: notes,
        status: status,
        priority: priority,
        dueAt: dueAt,
        myDayDate: myDayDate,
        estimatedMinutes: estimatedMinutes,
        listId: listId,
        sortOrder: sortOrder,
        tagIds: List.unmodifiable(ids),
        source: source,
        updatedAt: updatedAt,
        deletedAt: deletedAt,
      );

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: json['id'] as String,
        parentId: json['parentId'] as String?,
        title: json['title'] as String,
        notes: json['notes'] as String?,
        status: json['status'] as String? ?? 'TODO',
        priority: json['priority'] as int? ?? 0,
        dueAt: _parseDate(json['dueAt']),
        myDayDate: _parseDate(json['myDayDate']),
        estimatedMinutes: json['estimatedMinutes'] as int?,
        listId: json['listId'] as String?,
        sortOrder: json['sortOrder'] as int? ?? 0,
        tagIds: _parseStringList(json['tagIds']),
        source: json['source'] as String? ?? 'MANUAL',
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: _parseDate(json['deletedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'parentId': parentId,
        'title': title,
        'notes': notes,
        'status': status,
        'priority': priority,
        'dueAt': dueAt?.toIso8601String(),
        'myDayDate': myDayDate?.toIso8601String(),
        'estimatedMinutes': estimatedMinutes,
        'listId': listId,
        'sortOrder': sortOrder,
        'tagIds': tagIds,
        'source': source,
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
}

List<String> _parseStringList(dynamic value) {
  if (value is List) return value.map((id) => id.toString()).toList();
  if (value is String) {
    try {
      return (jsonDecode(value) as List).map((id) => id.toString()).toList();
    } catch (_) {
      return const [];
    }
  }
  return const [];
}

class DailyReview {
  final String id;
  final DateTime localDate;
  final int plannedCount;
  final int completedCount;
  final int unfinishedCount;
  final int deferredCount;
  final int estimatedMinutes;
  final int actualMinutes;
  final String actualTimeBasis;
  final String? nextDayFirstTask;
  final String advice;
  final List<dynamic> suggestions;
  final String source;
  final String? aiSummary;
  final DateTime generatedAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  const DailyReview({
    required this.id,
    required this.localDate,
    this.plannedCount = 0,
    this.completedCount = 0,
    this.unfinishedCount = 0,
    this.deferredCount = 0,
    this.estimatedMinutes = 0,
    this.actualMinutes = 0,
    this.actualTimeBasis = 'COMPLETED_CONFIRMED_EVENT_DURATION_OTHERWISE_ZERO',
    this.nextDayFirstTask,
    this.advice = '',
    this.suggestions = const [],
    this.source = 'CLIENT',
    this.aiSummary,
    required this.generatedAt,
    required this.updatedAt,
    this.deletedAt,
  });

  factory DailyReview.fromJson(Map<String, dynamic> json) => DailyReview(
        id: json['id'] as String,
        localDate: DateTime.parse(json['localDate'] as String),
        plannedCount: json['plannedCount'] as int? ?? 0,
        completedCount: json['completedCount'] as int? ?? 0,
        unfinishedCount: json['unfinishedCount'] as int? ?? 0,
        deferredCount: json['deferredCount'] as int? ?? 0,
        estimatedMinutes: json['estimatedMinutes'] as int? ?? 0,
        actualMinutes: json['actualMinutes'] as int? ?? 0,
        actualTimeBasis:
            json['actualTimeBasis'] as String? ?? 'CLIENT_REPORTED',
        nextDayFirstTask: json['nextDayFirstTask'] as String?,
        advice: json['advice'] as String? ?? '',
        suggestions: json['suggestions'] as List<dynamic>? ?? const [],
        source: json['source'] as String? ?? 'RULE',
        aiSummary: json['aiSummary'] as String?,
        generatedAt: DateTime.parse(json['generatedAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: _parseDate(json['deletedAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'localDate': localDate.toIso8601String(),
        'plannedCount': plannedCount,
        'completedCount': completedCount,
        'unfinishedCount': unfinishedCount,
        'deferredCount': deferredCount,
        'estimatedMinutes': estimatedMinutes,
        'actualMinutes': actualMinutes,
        'actualTimeBasis': actualTimeBasis,
        'nextDayFirstTask': nextDayFirstTask,
        'advice': advice,
        'suggestions': suggestions,
        'source': source,
        'aiSummary': aiSummary,
        'generatedAt': generatedAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
}

class UserProfile {
  final String id;
  final String email;
  final String? displayName;
  final String timezone;
  final int workdayStartMinutes;
  final int workdayEndMinutes;
  final int dailyReviewTimeMinutes;
  final bool aiAutoAdjust;

  const UserProfile({
    required this.id,
    required this.email,
    this.displayName,
    this.timezone = 'Asia/Shanghai',
    this.workdayStartMinutes = 540,
    this.workdayEndMinutes = 1080,
    this.dailyReviewTimeMinutes = 1290,
    this.aiAutoAdjust = false,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        email: json['email'] as String,
        displayName: json['displayName'] as String?,
        timezone: json['timezone'] as String? ?? 'Asia/Shanghai',
        workdayStartMinutes: json['workdayStartMinutes'] as int? ?? 540,
        workdayEndMinutes: json['workdayEndMinutes'] as int? ?? 1080,
        dailyReviewTimeMinutes: json['dailyReviewTimeMinutes'] as int? ?? 1290,
        aiAutoAdjust: json['aiAutoAdjust'] as bool? ?? false,
      );
}

enum TodayLogKind { note, eventCompleted, eventIncomplete, taskCompleted }

class TodayLogEntry {
  final String id;
  final String content;
  final DateTime occurredAt;
  final DateTime updatedAt;
  final TodayLogKind kind;
  final String? eventId;
  final String? taskId;

  const TodayLogEntry({
    required this.id,
    required this.content,
    required this.occurredAt,
    required this.updatedAt,
    this.kind = TodayLogKind.note,
    this.eventId,
    this.taskId,
  });

  factory TodayLogEntry.fromJson(Map<String, dynamic> json) => TodayLogEntry(
        id: json['id'] as String,
        content: json['content'] as String,
        occurredAt: DateTime.parse(json['occurredAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        kind: TodayLogKind.values.firstWhere(
          (value) => value.name == json['kind'],
          orElse: () => TodayLogKind.note,
        ),
        eventId: json['eventId'] as String?,
        taskId: json['taskId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'occurredAt': occurredAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'kind': kind.name,
        'eventId': eventId,
        'taskId': taskId,
      };
}

class AiChatMessage {
  final String id;
  final String role; // USER / ASSISTANT
  final String content;
  final DateTime? createdAt;

  const AiChatMessage(
      {required this.id,
      required this.role,
      required this.content,
      this.createdAt});

  bool get isUser => role == 'USER';

  factory AiChatMessage.fromJson(Map<String, dynamic> json) => AiChatMessage(
        id: json['id'] as String,
        role: json['role'] as String,
        content: json['content'] as String? ?? '',
        createdAt: json['createdAt'] == null
            ? null
            : DateTime.parse(json['createdAt'] as String),
      );
}

class AiConversationSummary {
  final String id;
  final String title;
  final DateTime lastMessageAt;

  const AiConversationSummary(
      {required this.id, required this.title, required this.lastMessageAt});

  factory AiConversationSummary.fromJson(Map<String, dynamic> json) =>
      AiConversationSummary(
        id: json['id'] as String,
        title: json['title'] as String? ?? '新对话',
        lastMessageAt: DateTime.parse(json['lastMessageAt'] as String),
      );
}
