import 'package:dio/dio.dart';
import 'package:smart_calendar/core/config/app_config.dart';
import 'package:smart_calendar/core/storage/token_storage.dart';

/// 全局 Dio 客户端：自动附带 Token，401 时单 flight 刷新。
class ApiClient {
  final Dio dio;
  final TokenStorage tokens;
  Future<bool>? _refreshing;

  ApiClient(this.tokens)
      : dio = Dio(BaseOptions(
          baseUrl: AppConfig.apiBaseUrl,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 90), // AI 请求可能较慢
          sendTimeout: const Duration(seconds: 15),
        )) {
    dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await tokens.accessToken;
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        if (error.response?.statusCode != 401) {
          return handler.next(error);
        }
        final refreshed = await (_refreshing ??= _refresh());
        final ok = await refreshed;
        _refreshing = null;
        if (!ok) return handler.next(error);

        final token = await tokens.accessToken;
        final opts = error.requestOptions;
        opts.headers['Authorization'] = 'Bearer $token';
        try {
          final response = await dio.fetch(opts);
          return handler.resolve(response);
        } catch (e) {
          return handler.next(error);
        }
      },
    ));
  }

  Future<bool> _refresh() async {
    final refreshToken = await tokens.refreshToken;
    if (refreshToken == null) return false;
    try {
      // 独立实例，避免拦截器递归
      final response =
          await Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl)).post(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      await tokens.saveTokens(
        response.data['accessToken'] as String,
        response.data['refreshToken'] as String,
      );
      return true;
    } catch (_) {
      await tokens.clear();
      return false;
    }
  }

  /// 提取后端返回的可读错误信息
  static String errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final message = data['message'];
        if (message is String) return message;
        if (message is List) return message.join('；');
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.connectionError) {
        return '无法连接服务器，请检查网络';
      }
      if (error.type == DioExceptionType.receiveTimeout) {
        return '服务器响应超时，请稍后重试';
      }
    }
    return '操作失败，请稍后重试';
  }
}
