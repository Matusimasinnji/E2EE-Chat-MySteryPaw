import 'package:flutter_app/features/email_mode/data/mail_package_import_store.dart';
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
}

void main() {
  test('status can flow pending to decrypted to applied', () async {
    final store = MailPackageImportStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    const pending = MailPackageImportRecord(
      packageId: 'pkg_1',
      canonicalHash: 'sha256:pkg_1',
      importedAt: 1,
      status: MailPackageImportStatus.pendingVerification,
    );
    await store.writeRecord('user_a', pending);
    await store.writeRecord(
      'user_a',
      pending.copyWith(
        status: MailPackageImportStatus.decryptedPreview,
        innerMessageId: 'msg_1',
      ),
    );
    await store.writeRecord(
      'user_a',
      pending.copyWith(
        status: MailPackageImportStatus.appliedToConversation,
        innerMessageId: 'msg_1',
        appliedConversationId: 'conv_1',
        appliedMessageId: 'email_msg_1',
        appliedAt: 3,
      ),
    );

    final record = await store.readRecord('user_a', 'pkg_1');
    expect(record?.status, MailPackageImportStatus.appliedToConversation);
    expect(record?.innerMessageId, 'msg_1');
    expect(record?.appliedConversationId, 'conv_1');
    expect(record?.appliedMessageId, 'email_msg_1');
    expect(record?.appliedAt, 3);
  });

  test('duplicate package detection still works', () async {
    final store = MailPackageImportStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    await store.writeRecord(
      'user_a',
      const MailPackageImportRecord(
        packageId: 'pkg_1',
        canonicalHash: 'sha256:pkg_1',
        importedAt: 1,
        status: MailPackageImportStatus.decryptedPreview,
      ),
    );

    final decision = await store.inspectOuterPackage(
      userId: 'user_a',
      packageId: 'pkg_1',
    );
    expect(decision.status, MailPackageImportStatus.duplicatePackage);
  });
}
