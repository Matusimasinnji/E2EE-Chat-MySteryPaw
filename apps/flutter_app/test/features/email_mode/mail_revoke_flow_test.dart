import 'dart:convert';

import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/features/conversations/data/conversation_cache_repository.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_import_store.dart';
import 'package:flutter_app/features/email_mode/data/mail_revoke_flow_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(
          {required String key,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          WindowsOptions? wOptions,
          MacOsOptions? mOptions}) async =>
      _store[key];

  @override
  Future<void> write(
      {required String key,
      required String? value,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      WindowsOptions? wOptions,
      MacOsOptions? mOptions}) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }
}

class InMemorySyncSettingsStore implements SyncSettingsStore {
  @override
  Future<String?> read() async =>
      jsonEncode(SyncSettings.defaultSettings.toJson());

  @override
  Future<void> write(String value) async {}
}

void main() {
  late ConversationCacheRepository cache;
  late MailPackageImportStore store;
  late MailRevokeFlowService service;

  setUp(() async {
    final storage = InMemoryFlutterSecureStorage();
    cache = ConversationCacheRepository(
      storage: storage,
      settingsRepository:
          SyncSettingsRepository(store: InMemorySyncSettingsStore()),
    );
    store = MailPackageImportStore(storage: storage);
    service = MailRevokeFlowService(cache: cache, importStore: store);
    await cache.writeMessages('user_a', 'conv_1', [
      CiphertextMessage(
        id: 'message_1',
        conversationId: 'conv_1',
        senderUserId: 'peer',
        senderDeviceId: 'device',
        ciphertext: 'cipher',
        nonce: 'nonce',
        headerJson: jsonEncode({'messageSeq': 8}),
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
    ]);
  });

  test('sender can revoke own message', () async {
    final result = await service.applyRevoke(
      userId: 'user_a',
      packageId: 'revoke_1',
      canonicalHash: 'sha256:revoke',
      payload: const MailRevokeInnerPayload(
        conversationId: 'conv_1',
        targetSeq: 8,
        reasonCode: 'sender_recalled',
        createdAt: 2,
      ),
      revokerUserId: 'peer',
    );

    expect(result.applied, isTrue);
    expect((await cache.readMessages('user_a', 'conv_1')).single.isRecalled,
        isTrue);
  });

  test('non sender revoke fails and becomes pending', () async {
    final result = await service.applyRevoke(
      userId: 'user_a',
      packageId: 'revoke_2',
      canonicalHash: 'sha256:revoke',
      payload: const MailRevokeInnerPayload(
        conversationId: 'conv_1',
        targetSeq: 8,
        reasonCode: 'sender_recalled',
        createdAt: 2,
      ),
      revokerUserId: 'other',
    );

    expect(result.applied, isFalse);
    expect(result.pending, isTrue);
    expect((await cache.readMessages('user_a', 'conv_1')).single.isRecalled,
        isFalse);
  });
}
