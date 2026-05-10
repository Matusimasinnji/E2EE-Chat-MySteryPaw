import 'session_cookie_store_base.dart';

Future<SessionCookieStore> createSessionCookieStore() async {
  return const NoopSessionCookieStore();
}
