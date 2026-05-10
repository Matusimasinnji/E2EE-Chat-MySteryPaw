export 'session_cookie_store_base.dart';

import 'session_cookie_store_base.dart';
import 'session_cookie_store_stub.dart'
    if (dart.library.io) 'session_cookie_store_native.dart'
    if (dart.library.html) 'session_cookie_store_web.dart' as platform;

Future<SessionCookieStore> createSessionCookieStore() {
  return platform.createSessionCookieStore();
}
