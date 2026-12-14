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
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] == null ? null : DateTime.parse(json['deletedAt'] as String),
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
        'updatedAt': updatedAt.toIso8601String(),
        'deletedAt': deletedAt?.toIso8601String(),
      };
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

class TaskItem {
  final String id;
  final String? parentId;
  final String title;
  final String? notes;
  final String status; // TODO / IN_PROGRESS / DONE / CANCELLED
  final int priority;
  final DateTime? dueAt;
  final int? estimatedMinutes;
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
    this.estimatedMinutes,
    this.source = 'MANUAL',
    required this.updatedAt,
    this.deletedAt,
  });

  bool get isDone => status == 'DONE';
  bool get isDeleted => deletedAt != null;

  factory TaskItem.fromJson(Map<String, dynamic> json) => TaskItem(
        id: json['id'] as String,
        parentId: json['parentId'] as String?,
        title: json['title'] as String,
        notes: json['notes'] as String?,
        status: json['status'] as String? ?? 'TODO',
        priority: json['priority'] as int? ?? 0,
        dueAt: json['dueAt'] == null ? null : DateTime.parse(json['dueAt'] as String),
        estimatedMinutes: json['estimatedMinutes'] as int?,
        source: json['source'] as String? ?? 'MANUAL',
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] == null ? null : DateTime.parse(json['deletedAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'parentId': parentId,
        'title': title,
        'notes': notes,
        'status': status,
        'priority': priority,
        'dueAt': dueAt?.toIso8601String(),
        'estimatedMinutes': estimatedMinutes,
        'source': source,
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

  const UserProfile({
    required this.id,
    required this.email,
    this.displayName,
    this.timezone = 'Asia/Shanghai',
    this.workdayStartMinutes = 540,
    this.workdayEndMinutes = 1080,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        email: json['email'] as String,
        displayName: json['displayName'] as String?,
        timezone: json['timezone'] as String? ?? 'Asia/Shanghai',
        workdayStartMinutes: json['workdayStartMinutes'] as int? ?? 540,
        workdayEndMinutes: json['workdayEndMinutes'] as int? ?? 1080,
      );
}

class AiChatMessage {
  final String id;
  final String role; // USER / ASSISTANT
  final String content;
  final DateTime? createdAt;

  const AiChatMessage({required this.id, required this.role, required this.content, this.createdAt});

  bool get isUser => role == 'USER';

  factory AiChatMessage.fromJson(Map<String, dynamic> json) => AiChatMessage(
        id: json['id'] as String,
        role: json['role'] as String,
        content: json['content'] as String? ?? '',
        createdAt: json['createdAt'] == null ? null : DateTime.parse(json['createdAt'] as String),
      );
}

class AiConversationSummary {
  final String id;
  final String title;
  final DateTime lastMessageAt;

  const AiConversationSummary({required this.id, required this.title, required this.lastMessageAt});

  factory AiConversationSummary.fromJson(Map<String, dynamic> json) => AiConversationSummary(
        id: json['id'] as String,
        title: json['title'] as String? ?? '新对话',
        lastMessageAt: DateTime.parse(json['lastMessageAt'] as String),
      );
}
