import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'session_cookie_store_base.dart';

Future<SessionCookieStore> createSessionCookieStore() async {
  return NativeSessionCookieStore();
}

class NativeSessionCookieStore implements SessionCookieStore {
  NativeSessionCookieStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _cookieStorageKey = 'e2ee.session.cookie';
  final FlutterSecureStorage _storage;

  String? _tokenFromCookie(String cookie) {
    for (final part in cookie.split(';')) {
      final trimmed = part.trim();
      if (trimmed.startsWith('$sessionCookieName=')) {
        final token = trimmed.substring('$sessionCookieName='.length);
        return token.isEmpty ? null : token;
      }
    }
    return null;
  }

  @override
  void addInterceptors(Dio dio) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final cookie = await _storage.read(key: _cookieStorageKey);
          if (cookie != null && cookie.isNotEmpty) {
            options.headers['Cookie'] = cookie;
          }
          handler.next(options);
        },
        onResponse: (response, handler) async {
          final setCookies = response.headers['set-cookie'] ?? const [];
          String? sessionCookie;
          for (final value in setCookies) {
            final cookie = value.split(';').first.trim();
            if (cookie.startsWith('$sessionCookieName=')) {
              sessionCookie = cookie;
            }
          }
          if (sessionCookie != null) {
            if (sessionCookie.endsWith('=')) {
              await _storage.delete(key: _cookieStorageKey);
            } else {
              await _storage.write(
                  key: _cookieStorageKey, value: sessionCookie);
            }
          }
          handler.next(response);
        },
      ),
    );
  }

  @override
  Future<String?> readSessionToken() async {
    final cookie = await _storage.read(key: _cookieStorageKey);
    if (cookie == null || cookie.isEmpty) {
      return null;
    }
    return _tokenFromCookie(cookie);
  }

  @override
  Future<void> clear() {
    return _storage.delete(key: _cookieStorageKey);
  }

  @override
  String get storageDescription => 'secure storage session cookie';
}
