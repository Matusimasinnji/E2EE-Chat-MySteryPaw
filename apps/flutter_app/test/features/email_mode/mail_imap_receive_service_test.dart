import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/features/conversations/data/conversation_cache_repository.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/email_mode/data/email_account_models.dart';
import 'package:flutter_app/features/email_mode/data/email_mode_repository.dart';
import 'package:flutter_app/features/email_mode/data/mail_imap_receive_service.dart';
import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_app/features/email_mode/data/mail_mime_parser.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_codec.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_import_store.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_security_service.dart';
import 'package:flutter_app/features/email_mode/data/mail_payload_crypto_service.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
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

class InMemorySyncSettingsStore implements SyncSettingsStore {
  String? _value = jsonEncode(SyncSettings.defaultSettings.toJson());

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async {
    _value = value;
  }
}

class FakeImapTransport implements MailImapTransport {
  FakeImapTransport(this.messages);

  final List<MailImapRawMessage> messages;

  @override
  Future<void> checkLogin(MailImapConnectRequest request) async {}

  @override
  Future<List<MailImapRawMessage>> fetchRecentMessages(
    MailImapConnectRequest request,
  ) async =>
      messages;
}

class FakeIdentityKeyStore implements IdentityKeyStore {
  FakeIdentityKeyStore(this.material);

  final IdentityKeyMaterial material;

  @override
  Future<IdentityKeyRecord?> read() async => material.record;

  @override
  Future<List<IdentityKeyRecord>> readAll() async => [material.record];

  @override
  Future<IdentityKeyMaterial?> readMaterial() async => material;

  @override
  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId) async =>
      keyId == material.record.keyId ? material : null;

  @override
  Future<List<IdentityKeyMaterial>> readAllMaterials() async => [material];

  @override
  Future<void> write({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
    bool setActive = true,
  }) async {}

  @override
  Future<void> writeAll({
    required List<IdentityKeyMaterial> materials,
    required String activeKeyId,
    String? serverDeviceId,
    bool replaceExisting = true,
  }) async {}

  @override
  Future<void> updateServerDeviceId(String serverDeviceId) async {}

  @override
  Future<void> deleteKey(String keyId) async {}

  @override
  Future<void> delete() async {}

  @override
  Future<IdentityKeyRecord?> detectLegacyKey() async => null;

  @override
  Future<void> bindLegacyKeyToUser() async {}

  @override
  Future<void> deleteLegacyKeyWithoutBinding() async {}
}

String _b64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

Future<IdentityKeyMaterial> _testMaterial() async {
  final pair = await Ed25519().newKeyPair();
  final privateBytes = await pair.extractPrivateKeyBytes();
  final publicKey = await pair.extractPublicKey();
  return IdentityKeyMaterial(
    record: IdentityKeyRecord(
      keyId: 'key_1',
      identityPublicKey: 'ed25519:${_b64(publicKey.bytes)}',
      encryptionPublicKey: 'x25519:test',
      fingerprint: 'fingerprint',
      createdAt: 1770000000000,
    ),
    ed25519PrivateKey: _b64(privateBytes),
    x25519PrivateKey: 'x25519-private',
  );
}

void main() {
  late InMemoryFlutterSecureStorage storage;
  late EmailModeRepository emailRepository;
  late MailPackageImportStore importStore;
  late ConversationCacheRepository conversationCache;
  late IdentityKeyMaterial material;

  setUp(() async {
    storage = InMemoryFlutterSecureStorage();
    emailRepository = EmailModeRepository(storage: storage);
    importStore = MailPackageImportStore(storage: storage);
    conversationCache = ConversationCacheRepository(
      storage: storage,
      settingsRepository: SyncSettingsRepository(
        store: InMemorySyncSettingsStore(),
      ),
    );
    material = await _testMaterial();
    await conversationCache.writeConversations('user_a', [
      ConversationSummary(
        id: 'conv_1',
        title: 'Peer',
        createdByUserId: 'peer_user',
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1770000000000),
      ),
    ]);
  });

  EmailAccount account({
    EmailAccountRole role = EmailAccountRole.sendAndReceive,
    String imapHost = 'imap.example.com',
  }) {
    return EmailAccount(
      id: 'account_1',
      userId: 'user_a',
      displayName: 'Mail',
      emailAddress: 'me@example.com',
      providerId: 'custom',
      role: role,
      smtpHost: 'smtp.example.com',
      smtpPort: 587,
      smtpSecure: false,
      imapHost: imapHost,
      imapPort: 993,
      imapSecure: true,
      authType: EmailAuthType.appPassword,
      credentialRef: 'cred_1',
      enabled: true,
      createdAt: 1,
      updatedAt: 1,
    );
  }

  Future<String> mailBody() async {
    final codec = MailPackageCodec();
    final payload = MailMessageInnerPayload(
      conversationId: 'conv_1',
      conversationEpoch: 1,
      messageSeq: 1,
      previousEnvelopeHash: '',
      senderUserId: 'peer_user',
      senderDeviceId: 'peer_device',
      recipientUserIds: const ['user_a'],
      keyVersion: 1,
      message: const {
        'kind': 'text',
        'messageId': 'msg_1',
        'body': 'hello',
        'attachments': <Object?>[],
      },
      antiReplay: const {
        'innerPackageId': 'inner_1',
        'createdAt': 1770000000000,
      },
    );
    final encrypted = await MailPayloadCryptoService().encryptLocalDev(
      userId: 'user_a',
      cleartext: codec.canonicalJson(payload.toJson()),
    );
    final envelope =
        await MailPackageSecurityService(codec: codec).signEnvelope(
      material: material,
      packageId: 'pkg_1',
      routingHint: 'routing',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: encrypted.payloadCiphertext,
      payloadNonce: encrypted.payloadNonce,
      cipherSuite: MailPayloadCryptoService.localDevCipherSuite,
    );
    return codec.buildMailBody(envelope);
  }

  test('receive-only validation rejects non receive account', () async {
    await emailRepository.saveAccount(
      account(role: EmailAccountRole.sendOnly),
      credentialSecret: 'secret',
    );
    final service = MailImapReceiveService(
      emailRepository: emailRepository,
      importStore: importStore,
      conversationCache: conversationCache,
      identityKeyManager:
          IdentityKeyManager(store: FakeIdentityKeyStore(material)),
      transport: FakeImapTransport(const []),
    );

    expect(
      service.scanAccount(
          userId: 'user_a', account: account(role: EmailAccountRole.sendOnly)),
      throwsA(isA<MailImapException>()),
    );
  });

  test('missing IMAP configuration fails', () async {
    await emailRepository.saveAccount(
      account(imapHost: ''),
      credentialSecret: 'secret',
    );
    final service = MailImapReceiveService(
      emailRepository: emailRepository,
      importStore: importStore,
      conversationCache: conversationCache,
      identityKeyManager:
          IdentityKeyManager(store: FakeIdentityKeyStore(material)),
      transport: FakeImapTransport(const []),
    );

    expect(
      service.scanAccount(userId: 'user_a', account: account(imapHost: '')),
      throwsA(isA<MailImapException>()),
    );
  });

  test('extracts BEGIN END mail package and reports applicable message',
      () async {
    await emailRepository.saveAccount(account(), credentialSecret: 'secret');
    final body = await mailBody();
    final service = MailImapReceiveService(
      emailRepository: emailRepository,
      importStore: importStore,
      conversationCache: conversationCache,
      identityKeyManager:
          IdentityKeyManager(store: FakeIdentityKeyStore(material)),
      transport: FakeImapTransport([
        MailImapRawMessage(
          id: 'mail_1',
          subject: MailPackageCodec.subject,
          body: body,
        ),
      ]),
    );

    final result = await service.scanAccount(
      userId: 'user_a',
      account: account(),
    );

    expect(result.foundPackages, 1);
    expect(result.decryptedPackages, 1);
    expect(result.applicableMessages, 1);
    expect(result.results.single.payload, isA<MailMessageInnerPayload>());
  });

  test('MIME parser extracts multipart quoted-printable html and attachments',
      () async {
    final body = await mailBody();
    final encodedBody = body.replaceAll('-', '=2D').replaceAll('\n', '=\n');
    final raw = [
      'Content-Type: multipart/mixed; boundary="outer"',
      '',
      '--outer',
      'Content-Type: multipart/alternative; boundary="alt"',
      '',
      '--alt',
      'Content-Type: text/plain; charset=utf-8',
      'Content-Transfer-Encoding: quoted-printable',
      '',
      encodedBody,
      '--alt',
      'Content-Type: text/html; charset=utf-8',
      '',
      '<html><body><p>ignored</p></body></html>',
      '--alt--',
      '--outer',
      'Content-Type: application/octet-stream; name="package.e2eepkg"',
      'Content-Disposition: attachment; filename="package.e2eepkg"',
      'Content-Transfer-Encoding: base64',
      '',
      base64Encode(utf8.encode(body)),
      '--outer--',
    ].join('\n');

    final parsed = const MailMimeParser().parse(raw);

    expect(parsed.packageTexts, hasLength(2));
    expect(parsed.parts.where((part) => part.isAttachment), hasLength(1));
  });

  test('duplicate package is skipped', () async {
    await emailRepository.saveAccount(account(), credentialSecret: 'secret');
    await importStore.writeRecord(
      'user_a',
      const MailPackageImportRecord(
        packageId: 'pkg_1',
        canonicalHash: 'sha256:x',
        importedAt: 1,
        status: MailPackageImportStatus.appliedToConversation,
      ),
    );
    final service = MailImapReceiveService(
      emailRepository: emailRepository,
      importStore: importStore,
      conversationCache: conversationCache,
      identityKeyManager:
          IdentityKeyManager(store: FakeIdentityKeyStore(material)),
      transport: FakeImapTransport([
        MailImapRawMessage(
          id: 'mail_1',
          subject: MailPackageCodec.subject,
          body: await mailBody(),
        ),
      ]),
    );

    final result = await service.scanAccount(
      userId: 'user_a',
      account: account(),
    );

    expect(result.duplicatePackages, 1);
    expect(
        result.results.single.status, MailPackageImportStatus.duplicatePackage);
  });

  test('scanned UID is not processed twice', () async {
    await emailRepository.saveAccount(account(), credentialSecret: 'secret');
    final body = await mailBody();
    final service = MailImapReceiveService(
      emailRepository: emailRepository,
      importStore: importStore,
      conversationCache: conversationCache,
      identityKeyManager:
          IdentityKeyManager(store: FakeIdentityKeyStore(material)),
      transport: FakeImapTransport([
        MailImapRawMessage(
          id: 'uid_1',
          subject: MailPackageCodec.subject,
          body: body,
        ),
      ]),
    );

    final first =
        await service.scanAccount(userId: 'user_a', account: account());
    final second =
        await service.scanAccount(userId: 'user_a', account: account());

    expect(first.foundPackages, 1);
    expect(second.foundPackages, 0);
  });
}
