import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final mailboxSettingsProvider = Provider<MailboxSettings>((ref) {
  return MailboxSettings();
});

final mailboxConfiguredProvider = FutureProvider.family<bool, String>((
  ref,
  userId,
) {
  return ref.watch(mailboxSettingsProvider).isConfigured(userId);
});

final mailboxAccountLabelProvider = FutureProvider.family<String?, String>((
  ref,
  userId,
) {
  return ref.watch(mailboxSettingsProvider).accountLabel(userId);
});

class MailboxSettings {
  MailboxSettings({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _configuredKey(String userId) => 'mailbox.$userId.configured';
  String _accountLabelKey(String userId) => 'mailbox.$userId.accountLabel';

  Future<bool> isConfigured(String userId) async {
    return await _storage.read(key: _configuredKey(userId)) == '1';
  }

  Future<String?> accountLabel(String userId) {
    return _storage.read(key: _accountLabelKey(userId));
  }

  Future<void> markConfigured({
    required String userId,
    required String accountLabel,
  }) async {
    await _storage.write(key: _configuredKey(userId), value: '1');
    await _storage.write(key: _accountLabelKey(userId), value: accountLabel);
  }
}
