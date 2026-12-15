import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/features/ai_chat/application/ai_controller.dart';

class EmbeddedAiAssistant extends ConsumerStatefulWidget {
  final AiRequestContext requestContext;
  final List<String> suggestions;

  const EmbeddedAiAssistant({
    super.key,
    required this.requestContext,
    required this.suggestions,
  });

  @override
  ConsumerState<EmbeddedAiAssistant> createState() =>
      _EmbeddedAiAssistantState();
}

class _EmbeddedAiAssistantState extends ConsumerState<EmbeddedAiAssistant> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _send([String? suggestion]) {
    final text = suggestion ?? _inputController.text;
    if (text.trim().isEmpty) return;
    _inputController.clear();
    ref.read(aiControllerProvider.notifier).send(
          text,
          context: widget.requestContext,
          allowWrites: false,
        );
  }

  void _scrollToLatest() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aiControllerProvider);
    ref.listen(aiControllerProvider, (previous, next) {
      if (next.messages.length != previous?.messages.length) {
        _scrollToLatest();
      }
    });
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.requestContext.surface} AI 助手'),
            Text(
              '已携带当前页面上下文 · 写入前需确认',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '新对话',
            onPressed: () =>
                ref.read(aiControllerProvider.notifier).openConversation(null),
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: state.messages.isEmpty
                ? _buildWelcome()
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    itemCount: state.messages.length,
                    itemBuilder: (context, index) =>
                        _CompactMessage(message: state.messages[index]),
                  ),
          ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              child: Text(
                state.error!,
                style: TextStyle(color: scheme.error),
              ),
            ),
          if (state.pendingConfirmation != null)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('以上操作尚未执行。确认后才会修改日程或任务。'),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: state.sending
                            ? null
                            : ref
                                .read(aiControllerProvider.notifier)
                                .cancelPendingWrite,
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: state.sending
                            ? null
                            : ref
                                .read(aiControllerProvider.notifier)
                                .confirmPendingWrite,
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('确认执行'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (state.sending)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Expanded(child: Text('AI 正在结合当前页面内容处理…')),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      enabled: !state.sending,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: '询问当前安排，或描述要做的调整…',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '发送',
                    onPressed: state.sending ? null : () => _send(),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWelcome() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.smart_toy_outlined,
            size: 42,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 14),
          Text(
            '直接基于这个页面继续',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const Text('无需重复说明当前日期和可见事项。'),
          const SizedBox(height: 18),
          ...widget.suggestions.map(
            (suggestion) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => _send(suggestion),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  child: Text(suggestion),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactMessage extends StatelessWidget {
  final AiChatMessage message;

  const _CompactMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 330),
        decoration: BoxDecoration(
          color: message.isUser ? scheme.primary : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(
          message.content,
          style: TextStyle(
            color: message.isUser ? scheme.onPrimary : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
