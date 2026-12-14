import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';
import 'package:smart_calendar/features/auth/application/auth_controller.dart';
import 'package:smart_calendar/features/calendar/application/calendar_controller.dart';
import 'package:smart_calendar/features/tasks/application/tasks_controller.dart';

class AiState {
  final List<AiConversationSummary> conversations;
  final String? activeConversationId;
  final List<AiChatMessage> messages;
  final bool sending;
  final bool loadingConversations;
  final String? error;

  const AiState({
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.sending = false,
    this.loadingConversations = false,
    this.error,
  });

  AiState copyWith({
    List<AiConversationSummary>? conversations,
    String? activeConversationId,
    List<AiChatMessage>? messages,
    bool? sending,
    bool? loadingConversations,
    String? error,
    bool clearError = false,
  }) =>
      AiState(
        conversations: conversations ?? this.conversations,
        activeConversationId: activeConversationId ?? this.activeConversationId,
        messages: messages ?? this.messages,
        sending: sending ?? this.sending,
        loadingConversations: loadingConversations ?? this.loadingConversations,
        error: clearError ? null : (error ?? this.error),
      );
}

final aiControllerProvider = NotifierProvider<AiController, AiState>(AiController.new);

class AiController extends Notifier<AiState> {
  static const _uuid = Uuid();

  @override
  AiState build() => const AiState();

  Future<void> loadConversations() async {
    state = state.copyWith(loadingConversations: true, clearError: true);
    try {
      final response = await ref.read(apiClientProvider).dio.get('/ai/conversations');
      final list = (response.data as List<dynamic>)
          .map((e) => AiConversationSummary.fromJson(e as Map<String, dynamic>))
          .toList();
      state = state.copyWith(conversations: list, loadingConversations: false);
    } catch (e) {
      state = state.copyWith(loadingConversations: false, error: ApiClient.errorMessage(e));
    }
  }

  Future<void> openConversation(String? conversationId) async {
    if (conversationId == null) {
      state = state.copyWith(activeConversationId: null, messages: const []);
      return;
    }
    state = state.copyWith(activeConversationId: conversationId, messages: const []);
    try {
      final response =
          await ref.read(apiClientProvider).dio.get('/ai/conversations/$conversationId/messages');
      final messages = (response.data as List<dynamic>)
          .map((e) => AiChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
      state = state.copyWith(messages: messages);
    } catch (e) {
      state = state.copyWith(error: ApiClient.errorMessage(e));
    }
  }

  Future<void> send(String text) async {
    if (text.trim().isEmpty || state.sending) return;
    final userMessage = AiChatMessage(
      id: _uuid.v4(),
      role: 'USER',
      content: text.trim(),
      createdAt: DateTime.now(),
    );
    state = state.copyWith(
      messages: [...state.messages, userMessage],
      sending: true,
      clearError: true,
    );
    try {
      final response = await ref.read(apiClientProvider).dio.post('/ai/chat', data: {
        'conversationId': state.activeConversationId,
        'clientRequestId': _uuid.v4(),
        'message': text.trim(),
      });
      final data = response.data as Map<String, dynamic>;
      final reply = AiChatMessage(
        id: _uuid.v4(),
        role: 'ASSISTANT',
        content: data['message'] as String? ?? '',
        createdAt: DateTime.now(),
      );
      state = state.copyWith(
        activeConversationId: data['conversationId'] as String?,
        messages: [...state.messages, reply],
        sending: false,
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
}
