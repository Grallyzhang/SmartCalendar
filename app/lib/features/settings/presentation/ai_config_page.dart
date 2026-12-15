import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';

class AiConfigPage extends ConsumerStatefulWidget {
  const AiConfigPage({super.key});

  @override
  ConsumerState<AiConfigPage> createState() => _AiConfigPageState();
}

class _AiConfigPageState extends ConsumerState<AiConfigPage> {
  final _baseUrlController = TextEditingController();
  final _modelController = TextEditingController();
  final _apiKeyController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _hasApiKey = false;
  bool _isPersonal = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _modelController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response =
          await ref.read(apiClientProvider).dio.get('/users/me/ai-config');
      final data = response.data as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _baseUrlController.text =
            data['baseUrl'] as String? ?? 'https://api.deepseek.com/v1';
        _modelController.text = data['model'] as String? ?? 'deepseek-chat';
        _hasApiKey = data['hasApiKey'] as bool? ?? false;
        _isPersonal = data['isPersonal'] as bool? ?? false;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = ApiClient.errorMessage(e);
      });
    }
  }

  Future<void> _save({bool clearKey = false}) async {
    final baseUrl = _baseUrlController.text.trim();
    final model = _modelController.text.trim();
    if (baseUrl.isEmpty || model.isEmpty) {
      setState(() => _error = 'Base URL 和模型名称不能为空');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await ref.read(apiClientProvider).dio.patch(
        '/users/me/ai-config',
        data: {
          'baseUrl': baseUrl,
          'model': model,
          if (clearKey)
            'apiKey': ''
          else if (_apiKeyController.text.trim().isNotEmpty)
            'apiKey': _apiKeyController.text.trim(),
        },
      );
      final data = response.data as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _saving = false;
        _hasApiKey = data['hasApiKey'] as bool? ?? false;
        _isPersonal = data['isPersonal'] as bool? ?? false;
        _apiKeyController.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(clearKey ? '已清除当前账号保存的 API Key' : '大模型配置已保存到当前账号')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ApiClient.errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('大模型设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  '配置随当前账号保存在服务端，换电脑登录后仍可使用。',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'API Key 加密保存，完整内容不会回显。支持 DeepSeek、Kimi、通义、OpenAI 等 OpenAI 兼容端点。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _baseUrlController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Base URL',
                    hintText: 'https://api.deepseek.com/v1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _modelController,
                  decoration: const InputDecoration(
                    labelText: '模型',
                    hintText: 'deepseek-chat',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _apiKeyController,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'API Key',
                    hintText:
                        _hasApiKey ? '已保存；输入新 Key 可替换，留空保持不变' : '输入你的 API Key',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      _hasApiKey
                          ? Icons.check_circle_outline
                          : Icons.info_outline,
                      size: 18,
                      color: _hasApiKey
                          ? Colors.green
                          : Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _hasApiKey
                            ? (_isPersonal
                                ? '当前账号已保存 API Key'
                                : '正在使用服务端默认 API Key')
                            : '尚未配置 API Key',
                      ),
                    ),
                    if (_isPersonal)
                      TextButton(
                        onPressed: _saving ? null : () => _save(clearKey: true),
                        child: const Text('清除 Key'),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(_saving ? '保存中…' : '保存配置'),
                ),
              ],
            ),
    );
  }
}
