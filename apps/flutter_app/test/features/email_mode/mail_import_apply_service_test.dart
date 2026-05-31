import 'dart:convert';

import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/features/conversations/data/conversation_cache_repository.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/email_mode/data/mail_import_apply_service.dart';
import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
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
  String? _value = jsonEncode(
    SyncSettings.defaultSettings
        .copyWith(plaintextCacheMode: PlaintextCacheMode.session)
        .toJson(),
  );

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async {
    _value = value;
  }
}

void main() {
  late InMemoryFlutterSecureStorage storage;
  late ConversationCacheRepository cache;
  late MailPackageImportStore importStore;
  late MailImportApplyService service;

  setUp(() async {
    storage = InMemoryFlutterSecureStorage();
    cache = ConversationCacheRepository(
      storage: storage,
      settingsRepository: SyncSettingsRepository(
        store: InMemorySyncSettingsStore(),
      ),
    );
    importStore = MailPackageImportStore(storage: storage);
    service = MailImportApplyService(cache: cache, importStore: importStore);
    await cache.writeConversations('user_a', [
      ConversationSummary(
        id: 'conv_1',
        title: 'Peer',
        createdByUserId: 'peer_user',
        updatedAt: DateTime.fromMillisecondsSinceEpoch(1770000000000),
      ),
    ]);
  });

  MailMessageInnerPayload payload({
    String messageId = 'msg_1',
    String conversationId = 'conv_1',
  }) {
    return MailMessageInnerPayload(
      conversationId: conversationId,
      conversationEpoch: 1,
      messageSeq: 10,
      previousEnvelopeHash: 'sha256:prev',
      senderUserId: 'peer_user',
      senderDeviceId: 'peer_device',
      recipientUserIds: const ['user_a'],
      keyVersion: 1,
      message: {
        'kind': 'text',
        'messageId': messageId,
        'body': 'hello from mail',
        'attachments': const <Object?>[],
      },
      antiReplay: const {
        'innerPackageId': 'inner_1',
        'createdAt': 1770000000000,
      },
    );
  }

  test('message payload writes to target conversation', () async {
    final result = await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_1',
      canonicalHash: 'sha256:pkg_1',
      payload: payload(),
      localDevOnly: true,
    );

    expect(result.status, MailPackageImportStatus.appliedToConversation);
    expect(result.conversationId, 'conv_1');
    final messages = await cache.readMessages('user_a', 'conv_1');
    expect(messages, hasLength(1));
    expect(messages.single.id, 'email_msg_1');
    expect(messages.single.headerJson, contains('"source":"email_import"'));

    final record = await importStore.readRecord('user_a', 'pkg_1');
    expect(record?.status, MailPackageImportStatus.appliedToConversation);
    expect(record?.appliedConversationId, 'conv_1');
    expect(record?.appliedMessageId, 'email_msg_1');
    expect(record?.appliedAt, isNotNull);
  });

  test('duplicate packageId does not write twice', () async {
    await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_1',
      canonicalHash: 'sha256:pkg_1',
      payload: payload(),
      localDevOnly: true,
    );
    final second = await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_1',
      canonicalHash: 'sha256:pkg_1',
      payload: payload(),
      localDevOnly: true,
    );

    expect(second.status, MailPackageImportStatus.duplicatePackage);
    expect(await cache.readMessages('user_a', 'conv_1'), hasLength(1));
  });

  test('duplicate inner messageId does not write twice', () async {
    await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_1',
      canonicalHash: 'sha256:pkg_1',
      payload: payload(),
      localDevOnly: true,
    );
    final second = await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_2',
      canonicalHash: 'sha256:pkg_2',
      payload: payload(),
      localDevOnly: true,
    );

    expect(second.status, MailPackageImportStatus.duplicateInnerPackage);
    expect(await cache.readMessages('user_a', 'conv_1'), hasLength(1));
  });

  test('conversation not found is recorded', () async {
    final result = await service.applyMessagePayloadToConversation(
      userId: 'user_a',
      packageId: 'pkg_missing',
      canonicalHash: 'sha256:pkg_missing',
      payload: payload(conversationId: 'missing_conv'),
      localDevOnly: true,
    );

    expect(result.status, MailPackageImportStatus.conversationNotFound);
    final record = await importStore.readRecord('user_a', 'pkg_missing');
    expect(record?.status, MailPackageImportStatus.conversationNotFound);
    expect(await cache.readMessages('user_a', 'missing_conv'), isEmpty);
  });
}
