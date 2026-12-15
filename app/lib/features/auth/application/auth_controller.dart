import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:smart_calendar/core/models/models.dart';
import 'package:smart_calendar/core/network/api_client.dart';
import 'package:smart_calendar/core/providers.dart';

class AuthState {
  final bool restoring;
  final bool submitting;
  final UserProfile? user;
  final String? error;

  const AuthState(
      {this.restoring = true, this.submitting = false, this.user, this.error});

  bool get isAuthed => user != null;

  AuthState copyWith({
    bool? restoring,
    bool? submitting,
    UserProfile? user,
    String? error,
    bool clearUser = false,
    bool clearError = false,
  }) =>
      AuthState(
        restoring: restoring ?? this.restoring,
        submitting: submitting ?? this.submitting,
        user: clearUser ? null : (user ?? this.user),
        error: clearError ? null : (error ?? this.error),
      );
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    Future.microtask(restore);
    return const AuthState();
  }

  ApiClient get _api => ref.read(apiClientProvider);

  /// 启动恢复：有本地令牌则尝试获取用户信息
  Future<void> restore() async {
    final tokens = ref.read(tokenStorageProvider);
    if (await tokens.accessToken == null) {
      state = state.copyWith(restoring: false);
      return;
    }
    try {
      final response = await _api.dio.get('/auth/me');
      state = state.copyWith(
        restoring: false,
        user: UserProfile.fromJson(response.data as Map<String, dynamic>),
      );
    } catch (_) {
      await tokens.clear();
      state = state.copyWith(restoring: false);
    }
  }

  Future<bool> login(String email, String password) => _submit(
        '/auth/login',
        {'email': email.trim(), 'password': password},
      );

  Future<bool> register(String email, String password, String? displayName) =>
      _submit(
        '/auth/register',
        {
          'email': email.trim(),
          'password': password,
          if (displayName != null) 'displayName': displayName
        },
      );

  Future<bool> _submit(String path, Map<String, dynamic> data) async {
    state = state.copyWith(submitting: true, clearError: true);
    try {
      final response = await _api.dio.post(path, data: data);
      await ref.read(tokenStorageProvider).saveTokens(
            response.data['accessToken'] as String,
            response.data['refreshToken'] as String,
          );
      final me = await _api.dio.get('/auth/me');
      state = state.copyWith(
        submitting: false,
        user: UserProfile.fromJson(me.data as Map<String, dynamic>),
      );
      return true;
    } catch (e) {
      state =
          state.copyWith(submitting: false, error: ApiClient.errorMessage(e));
      return false;
    }
  }

  Future<void> logout() async {
    final userId = state.user?.id;
    try {
      final refreshToken = await ref.read(tokenStorageProvider).refreshToken;
      if (refreshToken != null) {
        await _api.dio
            .post('/auth/logout', data: {'refreshToken': refreshToken});
      }
    } catch (_) {
      // 退出登录不阻塞
    }
    await ref.read(tokenStorageProvider).clear();
    if (userId != null) {
      await ref.read(localDbProvider).clearUser(userId);
    }
    await ref.read(reminderServiceProvider).rescheduleAll(const []);
    await ref.read(waterReminderServiceProvider).cancel();
    state = state.copyWith(clearUser: true, clearError: true);
  }

  Future<void> updateProfile(Map<String, dynamic> patch) async {
    final response = await _api.dio.patch('/users/me', data: patch);
    state = state.copyWith(
        user: UserProfile.fromJson(response.data as Map<String, dynamic>));
  }
}
