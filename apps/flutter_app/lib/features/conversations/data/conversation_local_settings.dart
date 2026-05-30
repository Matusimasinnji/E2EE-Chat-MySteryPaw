import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final conversationLocalSettingsProvider =
    Provider<ConversationLocalSettings>((ref) {
  return ConversationLocalSettings();
});

final emailModeEnabledProvider =
    FutureProvider.family<bool, String>((ref, userId) {
  return ref.watch(conversationLocalSettingsProvider).emailModeEnabled(userId);
});

enum MailReceiptMode {
  off,
  manual,
  automatic,
}

enum MailKeyCrossCheckMode {
  off,
  standard,
  strict,
}

enum MailPackagePaddingMode {
  off,
  pad16kb,
  pad64kb,
  pad256kb,
}

class ConversationLocalSettings {
  ConversationLocalSettings({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _remarkKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.remark';
  String _pinnedKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.pinned';
  String _alwaysDecryptKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.alwaysDecrypt';
  String _savePeerPlaintextKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.savePeerPlaintext';
  String _secureScreenKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.secureScreen';
  String _privacyBlurKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.privacyBlur';
  String _globalPrivacyBlurKey(String userId) =>
      'conversation.$userId.globalPrivacyBlur';
  String _autoDownloadBytesKey(String userId) =>
      'conversation.$userId.autoDownloadBytes';
  String _syncCapturedMediaToGalleryKey(String userId) =>
      'conversation.$userId.syncCapturedMediaToGallery';
  String _emailModeEnabledKey(String userId) =>
      'conversation.$userId.emailModeEnabled';
  String _mailReceiptModeKey(String userId) =>
      'conversation.$userId.mailReceiptMode';
  String _mailKeyCrossCheckModeKey(String userId) =>
      'conversation.$userId.mailKeyCrossCheckMode';
  String _mailStrictVerificationEnabledKey(String userId) =>
      'conversation.$userId.mailStrictVerificationEnabled';
  String _mailPrivacySubjectEnabledKey(String userId) =>
      'conversation.$userId.mailPrivacySubjectEnabled';
  String _mailPackagePaddingModeKey(String userId) =>
      'conversation.$userId.mailPackagePaddingMode';
  String _autoDownloadBytesPerConversationKey(
          String userId, String conversationId) =>
      'conversation.$userId.$conversationId.autoDownloadBytes';
  String _peerFingerprintKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.peerFingerprint';
  String _lastReadAtKey(String userId, String conversationId) =>
      'conversation.$userId.$conversationId.lastReadAt';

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

  Future<bool> alwaysDecryptOnOpen(String userId, String conversationId) async {
    return await _storage.read(
            key: _alwaysDecryptKey(userId, conversationId)) ==
        '1';
  }

  Future<void> setAlwaysDecryptOnOpen(
    String userId,
    String conversationId,
    bool enabled,
  ) {
    final key = _alwaysDecryptKey(userId, conversationId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<bool> savePeerPlaintext(String userId, String conversationId) async {
    return await _storage.read(
            key: _savePeerPlaintextKey(userId, conversationId)) ==
        '1';
  }

  Future<void> setSavePeerPlaintext(
    String userId,
    String conversationId,
    bool enabled,
  ) {
    final key = _savePeerPlaintextKey(userId, conversationId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<bool> secureScreenEnabled(String userId, String conversationId) async {
    return await _storage.read(key: _secureScreenKey(userId, conversationId)) ==
        '1';
  }

  Future<void> setSecureScreenEnabled(
    String userId,
    String conversationId,
    bool enabled,
  ) {
    final key = _secureScreenKey(userId, conversationId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<bool> privacyBlurEnabled(String userId, String conversationId) async {
    final value =
        await _storage.read(key: _privacyBlurKey(userId, conversationId));
    return value != '0';
  }

  Future<void> setPrivacyBlurEnabled(
    String userId,
    String conversationId,
    bool enabled,
  ) {
    final key = _privacyBlurKey(userId, conversationId);
    return enabled
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: '0');
  }

  Future<bool> globalPrivacyBlurEnabled(String userId) async {
    final value = await _storage.read(key: _globalPrivacyBlurKey(userId));
    return value != '0';
  }

  Future<void> setGlobalPrivacyBlurEnabled(
    String userId,
    bool enabled,
  ) {
    final key = _globalPrivacyBlurKey(userId);
    return enabled
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: '0');
  }

  Future<int> autoDownloadBytes(String userId) async {
    return int.tryParse(
            await _storage.read(key: _autoDownloadBytesKey(userId)) ?? '') ??
        0;
  }

  Future<int> autoDownloadBytesForConversation(
      String userId, String conversationId) async {
    final perChat = await _storage.read(
        key: _autoDownloadBytesPerConversationKey(userId, conversationId));
    if (perChat != null && perChat.isNotEmpty) {
      return int.tryParse(perChat) ?? 0;
    }
    return autoDownloadBytes(userId);
  }

  Future<void> setAutoDownloadBytes(String userId, int bytes) {
    return _storage.write(
      key: _autoDownloadBytesKey(userId),
      value: bytes.clamp(0, 100 * 1024 * 1024).toString(),
    );
  }

  Future<bool> syncCapturedMediaToGallery(String userId) async {
    return await _storage.read(key: _syncCapturedMediaToGalleryKey(userId)) ==
        '1';
  }

  Future<void> setSyncCapturedMediaToGallery(String userId, bool enabled) {
    final key = _syncCapturedMediaToGalleryKey(userId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<bool> emailModeEnabled(String userId) async {
    return await _storage.read(key: _emailModeEnabledKey(userId)) == '1';
  }

  Future<void> setEmailModeEnabled(String userId, bool enabled) {
    final key = _emailModeEnabledKey(userId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<MailReceiptMode> mailReceiptMode(String userId) async {
    final raw = await _storage.read(key: _mailReceiptModeKey(userId));
    return MailReceiptMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => MailReceiptMode.off,
    );
  }

  Future<void> setMailReceiptMode(String userId, MailReceiptMode mode) {
    final key = _mailReceiptModeKey(userId);
    return mode == MailReceiptMode.off
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: mode.name);
  }

  Future<MailKeyCrossCheckMode> mailKeyCrossCheckMode(String userId) async {
    final raw = await _storage.read(key: _mailKeyCrossCheckModeKey(userId));
    return MailKeyCrossCheckMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => MailKeyCrossCheckMode.off,
    );
  }

  Future<void> setMailKeyCrossCheckMode(
    String userId,
    MailKeyCrossCheckMode mode,
  ) {
    final key = _mailKeyCrossCheckModeKey(userId);
    return mode == MailKeyCrossCheckMode.off
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: mode.name);
  }

  Future<bool> mailStrictVerificationEnabled(String userId) async {
    return await _storage.read(
            key: _mailStrictVerificationEnabledKey(userId)) ==
        '1';
  }

  Future<void> setMailStrictVerificationEnabled(
    String userId,
    bool enabled,
  ) {
    final key = _mailStrictVerificationEnabledKey(userId);
    return enabled
        ? _storage.write(key: key, value: '1')
        : _storage.delete(key: key);
  }

  Future<bool> mailPrivacySubjectEnabled(String userId) async {
    final value =
        await _storage.read(key: _mailPrivacySubjectEnabledKey(userId));
    return value != '0';
  }

  Future<void> setMailPrivacySubjectEnabled(String userId, bool enabled) {
    final key = _mailPrivacySubjectEnabledKey(userId);
    return enabled
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: '0');
  }

  Future<MailPackagePaddingMode> mailPackagePaddingMode(String userId) async {
    final raw = await _storage.read(key: _mailPackagePaddingModeKey(userId));
    return MailPackagePaddingMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => MailPackagePaddingMode.off,
    );
  }

  Future<void> setMailPackagePaddingMode(
    String userId,
    MailPackagePaddingMode mode,
  ) {
    final key = _mailPackagePaddingModeKey(userId);
    return mode == MailPackagePaddingMode.off
        ? _storage.delete(key: key)
        : _storage.write(key: key, value: mode.name);
  }

  Future<void> setAutoDownloadBytesForConversation(
    String userId,
    String conversationId,
    int bytes,
  ) {
    return _storage.write(
      key: _autoDownloadBytesPerConversationKey(userId, conversationId),
      value: bytes.clamp(0, 100 * 1024 * 1024).toString(),
    );
  }

  Future<String?> readPeerFingerprint(String userId, String conversationId) {
    return _storage.read(key: _peerFingerprintKey(userId, conversationId));
  }

  Future<void> writePeerFingerprint(
    String userId,
    String conversationId,
    String fingerprint,
  ) {
    return _storage.write(
      key: _peerFingerprintKey(userId, conversationId),
      value: fingerprint,
    );
  }

  Future<int> lastReadAt(String userId, String conversationId) async {
    return int.tryParse(
            await _storage.read(key: _lastReadAtKey(userId, conversationId)) ??
                '') ??
        0;
  }

  Future<void> markReadNow(String userId, String conversationId) {
    return _storage.write(
      key: _lastReadAtKey(userId, conversationId),
      value: DateTime.now().millisecondsSinceEpoch.toString(),
    );
  }
}
