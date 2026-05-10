import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'session_cookie_store_base.dart';

Future<SessionCookieStore> createSessionCookieStore() async {
  final directory = await getApplicationSupportDirectory();
  final storagePath = path.join(directory.path, 'cookies');
  return NativeSessionCookieStore(
    PersistCookieJar(storage: FileStorage(storagePath)),
    storagePath: storagePath,
  );
}

class NativeSessionCookieStore implements SessionCookieStore {
  NativeSessionCookieStore(this.cookieJar, {required this.storagePath});

  final CookieJar cookieJar;
  final String storagePath;

  @override
  void addInterceptors(Dio dio) {
    dio.interceptors.add(CookieManager(cookieJar));
  }

  @override
  Future<void> clear() {
    return cookieJar.deleteAll();
  }

  @override
  String get storageDescription => storagePath;
}
