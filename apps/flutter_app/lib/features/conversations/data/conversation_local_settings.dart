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
}
