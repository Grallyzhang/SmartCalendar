import 'dart:io';

class AppConfig {
  /// 编译期注入：--dart-define=API_BASE_URL=https://your-api.example.com/api/v1
  static const String _configuredApiBaseUrl =
      String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_configuredApiBaseUrl.isNotEmpty) return _configuredApiBaseUrl;
    if (Platform.isAndroid) return 'http://10.0.2.2:3000/api/v1';
    return 'http://localhost:3000/api/v1';
  }
}
