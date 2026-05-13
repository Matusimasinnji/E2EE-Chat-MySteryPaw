import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final conversationLocalSettingsProvider =
    Provider<ConversationLocalSettings>((ref) {
  return ConversationLocalSettings();
});

class ConversationLocalSettings {
  ConversationLocalSettings({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _remarkKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.remark';
  String _pinnedKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.pinned';

  Future<String?> readRemark(String userId, String conversationId) {
    return _storage.read(key: _remarkKey(userId, conversationId));
  }

  Future<void> writeRemark(
    String userId,
    String conversationId,
    String remark,
  ) {
    return _storage.write(
      key: _remarkKey(userId, conversationId),
      value: remark.trim(),
    );
  }

  Future<bool> isPinned(String userId, String conversationId) async {
    return await _storage.read(key: _pinnedKey(userId, conversationId)) == '1';
  }

  Future<void> setPinned(
    String userId,
    String conversationId,
    bool pinned,
  ) {
    final key = _pinnedKey(userId, conversationId);
    if (!pinned) {
      return _storage.delete(key: key);
    }
    return _storage.write(key: key, value: '1');
  }
}
