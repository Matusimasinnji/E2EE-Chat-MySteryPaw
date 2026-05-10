import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class SessionStore {
  Future<void> writeSessionMarker(String value);

  Future<String?> readSessionMarker();

  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _sessionMarkerKey = 'session_marker';
  final FlutterSecureStorage _storage;

  @override
  Future<void> writeSessionMarker(String value) {
    return _storage.write(key: _sessionMarkerKey, value: value);
  }

  @override
  Future<String?> readSessionMarker() {
    return _storage.read(key: _sessionMarkerKey);
  }

  @override
  Future<void> clear() {
    return _storage.delete(key: _sessionMarkerKey);
  }
}
