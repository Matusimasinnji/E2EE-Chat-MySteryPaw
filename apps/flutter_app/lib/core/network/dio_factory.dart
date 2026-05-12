import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/api_base_url_controller.dart';
import '../auth/session_controller.dart';
import 'api_client.dart';
import 'dio_platform_adapter.dart';
import 'session_cookie_store.dart';

final sessionCookieStoreProvider = Provider<SessionCookieStore>((ref) {
  return const NoopSessionCookieStore();
});

final dioProvider = Provider<Dio>((ref) {
  final apiBaseUrl = ref.watch(apiBaseUrlControllerProvider);
  final dio = Dio(
    BaseOptions(
      baseUrl: apiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      headers: const {'Content-Type': 'application/json'},
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  configureDioPlatformAdapter(dio);
  ref.watch(sessionCookieStoreProvider).addInterceptors(dio);
  return dio;
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final dio = ref.watch(dioProvider);
  return DioApiClient(
    dio,
    onUnauthorized: () {
      unawaited(ref.read(sessionCookieStoreProvider).clear());
      unawaited(ref.read(sessionControllerProvider.notifier).clear());
    },
  );
});
