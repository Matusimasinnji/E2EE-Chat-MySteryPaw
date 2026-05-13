import 'package:flutter/material.dart';
import 'package:flutter_app/core/network/api_client.dart';
import 'package:flutter_app/core/network/api_response.dart';
import 'package:flutter_app/features/auth/data/auth_repository.dart';
import 'package:flutter_app/features/auth/presentation/login_page.dart';
import 'package:flutter_app/features/auth/presentation/register_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class ThrowingApiClient implements ApiClient {
  @override
  Future<ApiEnvelope<Map<String, dynamic>>> getJson(String path) {
    throw StateError('boom');
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,
  }) {
    throw StateError('boom');
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> patchJson(
    String path, {
    Map<String, dynamic>? body,
  }) {
    throw StateError('boom');
  }

  @override
  Future<ApiEnvelope<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  }) {
    throw StateError('boom');
  }
}

void main() {
  testWidgets('login page shows an error when the request throws',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository(apiClient: ThrowingApiClient()),
          ),
        ],
        child: const MaterialApp(home: LoginPage()),
      ),
    );

    await tester.enterText(
        find.byType(TextFormField).at(0), 'user@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'password-123');
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();

    expect(find.text('登录失败，请检查网络或稍后重试'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
  });

  testWidgets('register page shows an error when the request throws',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository(apiClient: ThrowingApiClient()),
          ),
        ],
        child: const MaterialApp(home: RegisterPage()),
      ),
    );

    await tester.enterText(
        find.byType(TextFormField).at(0), 'user@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'User');
    await tester.enterText(find.byType(TextFormField).at(3), 'password-123');
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();

    expect(find.text('注册失败，请检查网络或稍后重试'), findsOneWidget);
    expect(find.text('注册'), findsOneWidget);
  });
}
