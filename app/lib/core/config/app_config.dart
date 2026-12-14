class AppConfig {
  /// 编译期注入：--dart-define=API_BASE_URL=https://your-api.example.com/api/v1
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:3000/api/v1',
  );
}
