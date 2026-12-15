import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

const _notProvided = Object();

class AiRequestContext {
  final String surface;
  final DateTime? selectedDate;
  final List<String> visibleItems;
  final List<TodayLogEntry> todayLogs;

  const AiRequestContext({
    required this.surface,
    this.selectedDate,
    this.visibleItems = const [],
    this.todayLogs = const [],
  });

  String toPromptText() {
    final localDate = selectedDate?.toLocal();
    final lines = [
      '当前页面：$surface',
      if (localDate != null) '当前选中日期：${localDate.toIso8601String()}',
      if (visibleItems.isNotEmpty) '当前页面可见事项：',
      ...visibleItems.take(40),
      if (todayLogs.isNotEmpty) '今日实际记录（按时间倒序）：',
      ...todayLogs.take(50).map((entry) {
        final associations = [
          if (entry.eventId != null) '日程ID=${entry.eventId}',
          if (entry.taskId != null) '任务ID=${entry.taskId}',
        ];
        return '- ${entry.occurredAt.toLocal().toIso8601String()} '
            '[${entry.kind.name}] ${entry.content}'
            '${associations.isEmpty ? '' : '（${associations.join('，')}）'}';
      }),
    ];
    final text = lines.join('\n');
    return text.length <= 11000 ? text : text.substring(0, 11000);
  }
}

class PendingAiConfirmation {
  final String text;
  final AiRequestContext? context;

  const PendingAiConfirmation({required this.text, this.context});
}

class AiState {
  final List<AiConversationSummary> conversations;
  final String? activeConversationId;
  final List<AiChatMessage> messages;
  final bool sending;
  final bool loadingConversations;
  final PendingAiConfirmation? pendingConfirmation;
  final String? error;

  const AiState({
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.sending = false,
    this.loadingConversations = false,
    this.pendingConfirmation,
    this.error,
  });

  AiState copyWith({
    List<AiConversationSummary>? conversations,
    Object? activeConversationId = _notProvided,
    List<AiChatMessage>? messages,
    bool? sending,
    bool? loadingConversations,
    Object? pendingConfirmation = _notProvided,
    String? error,
    bool clearError = false,
  }) =>
      AiState(
        conversations: conversations ?? this.conversations,
        activeConversationId: identical(activeConversationId, _notProvided)
            ? this.activeConversationId
            : activeConversationId as String?,
        messages: messages ?? this.messages,
        sending: sending ?? this.sending,
        loadingConversations: loadingConversations ?? this.loadingConversations,
        pendingConfirmation: identical(pendingConfirmation, _notProvided)
            ? this.pendingConfirmation
            : pendingConfirmation as PendingAiConfirmation?,
        error: clearError ? null : (error ?? this.error),
      );
}

final aiControllerProvider =
    NotifierProvider<AiController, AiState>(AiController.new);

class AiController extends Notifier<AiState> {
  static const _uuid = Uuid();

  @override
  AiState build() => const AiState();

  Future<void> loadConversations() async {
    state = state.copyWith(loadingConversations: true, clearError: true);
    try {
      final response =
          await ref.read(apiClientProvider).dio.get('/ai/conversations');
      final list = (response.data as List<dynamic>)
          .map((e) => AiConversationSummary.fromJson(e as Map<String, dynamic>))
          .toList();
      state = state.copyWith(conversations: list, loadingConversations: false);
    } catch (e) {
      state = state.copyWith(
          loadingConversations: false, error: ApiClient.errorMessage(e));
    }
  }

  Future<void> openConversation(String? conversationId) async {
    if (conversationId == null) {
      state = state.copyWith(
        activeConversationId: null,
        messages: const [],
        pendingConfirmation: null,
      );
      return;
    }
    state = state.copyWith(
      activeConversationId: conversationId,
      messages: const [],
      pendingConfirmation: null,
    );
    try {
      final response = await ref
          .read(apiClientProvider)
          .dio
          .get('/ai/conversations/$conversationId/messages');
      final messages = (response.data as List<dynamic>)
          .map((e) => AiChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
      state = state.copyWith(messages: messages);
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
    }
  }

  Future<void> send(
    String text, {
    AiRequestContext? context,
    bool allowWrites = true,
    bool isConfirmation = false,
  }) async {
    if (text.trim().isEmpty || state.sending) return;
    final content = text.trim();
    final userMessage = AiChatMessage(
      id: _uuid.v4(),
      role: 'USER',
      content: isConfirmation ? '确认执行：$content' : content,
      createdAt: DateTime.now(),
    );
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      sending: true,
      pendingConfirmation: null,
      clearError: true,
    );
    try {
      final response =
          await ref.read(apiClientProvider).dio.post('/ai/chat', data: {
        'conversationId': state.activeConversationId,
        'clientRequestId': _uuid.v4(),
        'message': isConfirmation ? '用户已确认，请执行此前预览的原始请求：$content' : content,
        'context': context?.toPromptText(),
        'allowWrites': allowWrites,
      });
      final data = response.data as Map<String, dynamic>;
      final reply = AiChatMessage(
        id: _uuid.v4(),
        role: 'ASSISTANT',
        content: data['message'] as String? ?? '',
        createdAt: DateTime.now(),
      );
      final requiresConfirmation = data['requiresConfirmation'] == true;
      state = state.copyWith(
        activeConversationId: data['conversationId'] as String?,
        messages: [...state.messages, reply],
        sending: false,
        pendingConfirmation: requiresConfirmation
            ? PendingAiConfirmation(text: content, context: context)
            : null,
      );

      // AI 改动了日程/任务 → 增量同步刷新本地缓存
      final changedEvents = (data['changedEventIds'] as List<dynamic>?) ?? [];
      final changedTasks = (data['changedTaskIds'] as List<dynamic>?) ?? [];
      if (changedEvents.isNotEmpty || changedTasks.isNotEmpty) {
        final userId = ref.read(authControllerProvider).user?.id;
        if (userId != null) {
          await ref.read(syncServiceProvider).syncAll(userId);
        }
        await ref.read(calendarControllerProvider.notifier).reload();
        await ref.read(tasksControllerProvider.notifier).reload();
      }
    } catch (e) {
      state = state.copyWith(sending: false, error: ApiClient.errorMessage(e));
    }
  }

  void cancelPendingWrite() {
    state = state.copyWith(pendingConfirmation: null);
  }

  Future<void> confirmPendingWrite() {
    final pending = state.pendingConfirmation;
    if (pending == null) return Future.value();
    return send(
      pending.text,
      context: pending.context,
      allowWrites: true,
      isConfirmation: true,
    );
  }
}
