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
  test('detects duplicate package and duplicate inner package', () async {
    final store = MailPackageImportStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    await store.writeRecord(
      'user_a',
      const MailPackageImportRecord(
        packageId: 'pkg_1',
        canonicalHash: 'sha256:one',
        importedAt: 1,
        status: MailPackageImportStatus.accepted,
        innerPackageId: 'inner_1',
      ),
    );

    expect(
      (await store.inspectOuterPackage(
        userId: 'user_a',
        packageId: 'pkg_1',
      ))
          .status,
      MailPackageImportStatus.duplicatePackage,
    );
    expect(
      (await store.inspectInnerMessage(
        userId: 'user_a',
        packageId: 'pkg_2',
        innerPackageId: 'inner_1',
        conversationId: 'conv',
        senderDeviceId: 'dev',
        messageSeq: 1,
        previousEnvelopeHash: 'sha256:none',
        strictVerification: false,
      ))
          .status,
      MailPackageImportStatus.duplicateInnerPackage,
    );
  });

  test('detects missing sequence and strict rejection', () async {
    final store = MailPackageImportStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    await store.writeRecord(
      'user_a',
      const MailPackageImportRecord(
        packageId: 'pkg_1',
        canonicalHash: 'sha256:one',
        importedAt: 1,
        status: MailPackageImportStatus.accepted,
        innerPackageId: 'inner_1',
        conversationId: 'conv',
        senderDeviceId: 'dev',
        messageSeq: 126,
        envelopeHash: 'sha256:env126',
      ),
    );

    final normal = await store.inspectInnerMessage(
      userId: 'user_a',
      packageId: 'pkg_128',
      innerPackageId: 'inner_128',
      conversationId: 'conv',
      senderDeviceId: 'dev',
      messageSeq: 128,
      previousEnvelopeHash: 'sha256:env126',
      strictVerification: false,
    );
    expect(normal.status, MailPackageImportStatus.missingPackage);
    expect(normal.missingSeq, [127]);

    final strict = await store.inspectInnerMessage(
      userId: 'user_a',
      packageId: 'pkg_128',
      innerPackageId: 'inner_128',
      conversationId: 'conv',
      senderDeviceId: 'dev',
      messageSeq: 128,
      previousEnvelopeHash: 'sha256:env126',
      strictVerification: true,
    );
    expect(strict.status, MailPackageImportStatus.rejected);
  });

  test('detects hash chain mismatch', () async {
    final store = MailPackageImportStore(
      storage: InMemoryFlutterSecureStorage(),
    );
    await store.writeRecord(
      'user_a',
      const MailPackageImportRecord(
        packageId: 'pkg_1',
        canonicalHash: 'sha256:one',
        importedAt: 1,
        status: MailPackageImportStatus.accepted,
        conversationId: 'conv',
        senderDeviceId: 'dev',
        messageSeq: 1,
        envelopeHash: 'sha256:env1',
      ),
    );

    final decision = await store.inspectInnerMessage(
      userId: 'user_a',
      packageId: 'pkg_2',
      innerPackageId: 'inner_2',
      conversationId: 'conv',
      senderDeviceId: 'dev',
      messageSeq: 2,
      previousEnvelopeHash: 'sha256:other',
      strictVerification: false,
    );
    expect(decision.status, MailPackageImportStatus.hashChainMismatch);
  });
}
