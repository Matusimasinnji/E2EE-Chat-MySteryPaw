import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_app/core/network/session_cookie_store_base.dart';
import 'package:flutter_app/core/network/session_cookie_store_native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class CapturingAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastHeaders;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastHeaders = Map<String, dynamic>.from(options.headers);
    if (options.path == '/auth/login') {
      return ResponseBody.fromString(
        jsonEncode({
          'ok': true,
          'data': {
            'user': {
              'id': 'user_1',
              'email': 'user@example.com',
              'displayName': 'User',
            },
          },
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          'set-cookie': [
            '$sessionCookieName=session-token; Path=/; HttpOnly',
          ],
        },
      );
    }

    return ResponseBody.fromString(
      jsonEncode({
        'ok': true,
        'data': {
          'user': {
            'id': 'user_1',
            'email': 'user@example.com',
            'displayName': 'User',
          },
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  InMemoryFlutterSecureStorage();

  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    return _store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
      return;
    }
    _store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    _store.remove(key);
  }
}

void main() {
  test('native CookieManager stores Set-Cookie and sends Cookie later',
      () async {
    final store = NativeSessionCookieStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    final adapter = CapturingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    store.addInterceptors(dio);

    await dio.post('/auth/login');
    await dio.get('/me');

    expect(
      adapter.lastHeaders?['cookie'] ?? adapter.lastHeaders?['Cookie'],
      '$sessionCookieName=session-token',
    );
  });

  test('native CookieJar clear removes persisted session cookies', () async {
    final store = NativeSessionCookieStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    final adapter = CapturingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    store.addInterceptors(dio);

    await dio.post('/auth/login');
    await store.clear();
    await dio.get('/me');

    expect(
      adapter.lastHeaders?['cookie'] ?? adapter.lastHeaders?['Cookie'] ?? '',
      isEmpty,
    );
  });
}
