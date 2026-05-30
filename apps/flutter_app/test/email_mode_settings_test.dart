import 'package:flutter_app/features/conversations/data/conversation_local_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
      return;
    }
    _store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    _store.remove(key);
  }
}

void main() {
  test('email mode settings defaults and read/write', () async {
    final settings = ConversationLocalSettings(
      storage: InMemoryFlutterSecureStorage(),
    );

    expect(await settings.emailModeEnabled('user_a'), isFalse);
    expect(await settings.mailReceiptMode('user_a'), MailReceiptMode.off);
    expect(
      await settings.mailKeyCrossCheckMode('user_a'),
      MailKeyCrossCheckMode.off,
    );
    expect(await settings.mailStrictVerificationEnabled('user_a'), isFalse);
    expect(await settings.mailPrivacySubjectEnabled('user_a'), isTrue);
    expect(
      await settings.mailPackagePaddingMode('user_a'),
      MailPackagePaddingMode.off,
    );

    await settings.setEmailModeEnabled('user_a', true);
    await settings.setMailReceiptMode('user_a', MailReceiptMode.automatic);
    await settings.setMailKeyCrossCheckMode(
      'user_a',
      MailKeyCrossCheckMode.strict,
    );
    await settings.setMailStrictVerificationEnabled('user_a', true);
    await settings.setMailPrivacySubjectEnabled('user_a', false);
    await settings.setMailPackagePaddingMode(
      'user_a',
      MailPackagePaddingMode.pad64kb,
    );

    expect(await settings.emailModeEnabled('user_a'), isTrue);
    expect(
      await settings.mailReceiptMode('user_a'),
      MailReceiptMode.automatic,
    );
    expect(
      await settings.mailKeyCrossCheckMode('user_a'),
      MailKeyCrossCheckMode.strict,
    );
    expect(await settings.mailStrictVerificationEnabled('user_a'), isTrue);
    expect(await settings.mailPrivacySubjectEnabled('user_a'), isFalse);
    expect(
      await settings.mailPackagePaddingMode('user_a'),
      MailPackagePaddingMode.pad64kb,
    );

    await settings.setEmailModeEnabled('user_a', false);
    expect(await settings.emailModeEnabled('user_a'), isFalse);
  });
}
