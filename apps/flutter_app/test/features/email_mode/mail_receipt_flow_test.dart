import 'dart:convert';

import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/features/conversations/data/conversation_cache_repository.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_import_store.dart';
import 'package:flutter_app/features/email_mode/data/mail_receipt_flow_service.dart';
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
  test('message write can generate and apply receipt once', () async {
    final storage = InMemoryFlutterSecureStorage();
    final cache = ConversationCacheRepository(
      storage: storage,
      settingsRepository:
          SyncSettingsRepository(store: InMemorySyncSettingsStore()),
    );
    final store = MailPackageImportStore(storage: storage);
    final service = MailReceiptFlowService(cache: cache, importStore: store);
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
    final receipt = MailReceiptInnerPayload(
      conversationId: 'conv_1',
      receivedSeq: 8,
      receivedEnvelopeHash: 'sha256:message',
      receiverUserId: 'user_a',
      receiverDeviceId: 'device_a',
      receivedAt: 2,
    );

    final applied = await service.applyReceipt(
      userId: 'user_a',
      packageId: 'receipt_1',
      canonicalHash: 'sha256:receipt',
      payload: receipt,
    );
    final duplicate = await service.applyReceipt(
      userId: 'user_a',
      packageId: 'receipt_1',
      canonicalHash: 'sha256:receipt',
      payload: receipt,
    );

    expect(applied, isTrue);
    expect(duplicate, isFalse);
    final message = (await cache.readMessages('user_a', 'conv_1')).single;
    expect(message.headerJson, contains('mailReceiptStatus'));
  });
}
