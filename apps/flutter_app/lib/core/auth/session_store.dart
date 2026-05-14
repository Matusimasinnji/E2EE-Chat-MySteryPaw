import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'session_state.dart';

abstract class SessionStore {
  Future<void> writeSessionMarker(String value);

  Future<String?> readSessionMarker();

  Future<void> writeCachedUser(SessionUser user);

  Future<SessionUser?> readCachedUser();

  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _sessionMarkerKey = 'session_marker';
  static const _cachedUserPrefix = 'cached_user:';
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
  Future<void> writeCachedUser(SessionUser user) {
    return _storage.write(
      key: _sessionMarkerKey,
      value:
          '$_cachedUserPrefix${user.id}|${user.email}|${user.displayName}|${user.contactCode ?? ''}|${user.isGuest}',
    );
  }

  @override
  Future<SessionUser?> readCachedUser() async {
    final raw = await readSessionMarker();
    if (raw == null || raw.isEmpty) return null;
    if (!raw.startsWith(_cachedUserPrefix)) {
      return SessionUser(
        id: raw,
        email: '',
        displayName: '离线用户',
      );
    }
    final parts = raw.substring(_cachedUserPrefix.length).split('|');
    if (parts.isEmpty || parts.first.isEmpty) return null;
    return SessionUser(
      id: parts[0],
      email: parts.length > 1 ? parts[1] : '',
      displayName: parts.length > 2 && parts[2].isNotEmpty ? parts[2] : '离线用户',
      contactCode: parts.length > 3 && parts[3].isNotEmpty ? parts[3] : null,
      isGuest: parts.length > 4 && parts[4] == 'true',
    );
  }

  @override
  Future<void> clear() {
    return _storage.delete(key: _sessionMarkerKey);
  }
}
