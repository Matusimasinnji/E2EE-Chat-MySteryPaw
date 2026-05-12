import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_state.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_response.dart';
import '../../../core/network/dio_factory.dart';
import 'auth_dtos.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(apiClient: ref.watch(apiClientProvider));
});

class AuthRepository {
  const AuthRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<SessionUser> login(LoginRequestDto dto) async {
    final response =
        await _apiClient.postJson('/auth/login', body: dto.toJson());
    return _readUserOrThrow(response);
  }

  Future<SessionUser> register(RegisterRequestDto dto) async {
    final response =
        await _apiClient.postJson('/auth/register', body: dto.toJson());
    return _readUserOrThrow(response);
  }

  Future<SessionUser> continueAsGuest() async {
    final response = await _apiClient.postJson(
      '/auth/guest',
      body: const {'deviceName': 'Guest device'},
    );
    return _readUserOrThrow(response);
  }

  Future<void> logout() async {
    await _apiClient.postJson('/auth/logout');
  }

  Future<SessionUser> updateDisplayName(String displayName) async {
    final response = await _apiClient.patchJson(
      '/me/profile',
      body: {'displayName': displayName},
    );
    return _readUserOrThrow(response);
  }

  Future<SessionUser> updateEmail({
    required String email,
    required String currentPassword,
  }) async {
    final response = await _apiClient.patchJson(
      '/me/email',
      body: {
        'email': email,
        'currentPassword': currentPassword,
      },
    );
    return _readUserOrThrow(response);
  }

  Future<void> updatePassword({
    required String currentPassword,
    required String nextPassword,
  }) async {
    final response = await _apiClient.patchJson(
      '/me/password',
      body: {
        'currentPassword': currentPassword,
        'nextPassword': nextPassword,
      },
    );
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('请求失败');
    }
  }

  Future<SessionUser?> me() async {
    final response = await _apiClient.getJson('/me');
    if (!response.ok) {
      return null;
    }
    return userFromData(response.data ?? const {});
  }

  SessionUser _readUserOrThrow(ApiEnvelope<Map<String, dynamic>> response) {
    if (!response.ok) {
      throw response.error?.toAppError() ?? const AppError('请求失败');
    }
    return userFromData(response.data ?? const {});
  }
}
