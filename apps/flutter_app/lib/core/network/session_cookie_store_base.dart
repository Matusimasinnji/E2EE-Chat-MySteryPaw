import 'package:dio/dio.dart';

const sessionCookieName = 'e2ee_session';

abstract class SessionCookieStore {
  void addInterceptors(Dio dio);

  Future<String?> readSessionToken();

  Future<void> clear();

  String get storageDescription;
}

class NoopSessionCookieStore implements SessionCookieStore {
  const NoopSessionCookieStore();

  @override
  void addInterceptors(Dio dio) {}

  @override
  Future<String?> readSessionToken() async => null;

  @override
  Future<void> clear() async {}

  @override
  String get storageDescription => 'browser-managed cookies';
}
