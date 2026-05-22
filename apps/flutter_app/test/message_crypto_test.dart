import 'dart:convert';

import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/security/group_key_store.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_app/security/message_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeIdentityKeyStore implements IdentityKeyStore {
  final materials = <String, IdentityKeyMaterial>{};
  String? activeKeyId;
  String? serverDeviceId;

  @override
  Future<void> delete() async {
    materials.clear();
    activeKeyId = null;
    serverDeviceId = null;
  }

  @override
  Future<void> deleteKey(String keyId) async {
    materials.remove(keyId);
    if (activeKeyId == keyId) {
      activeKeyId = materials.isEmpty ? null : materials.keys.first;
    }
  }

  @override
  Future<IdentityKeyRecord?> read() async => (await readMaterial())?.record;

  @override
  Future<List<IdentityKeyRecord>> readAll() async {
    return materials.values
        .map((material) => _withServer(material).record)
        .toList(growable: false);
  }

  @override
  Future<IdentityKeyMaterial?> readMaterial() async {
    final keyId = activeKeyId;
    if (keyId == null) {
      return null;
    }
    return readMaterialByKeyId(keyId);
  }

  @override
  Future<List<IdentityKeyMaterial>> readAllMaterials() async {
    return materials.values.map(_withServer).toList(growable: false);
  }

  @override
  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId) async {
    final material = materials[keyId];
    return material == null ? null : _withServer(material);
  }

  @override
  Future<void> updateServerDeviceId(String serverDeviceId) async {
    if (activeKeyId == null) {
      throw StateError('Device keys have not been generated.');
    }
    this.serverDeviceId = serverDeviceId;
  }

  @override
  Future<void> write({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
    bool setActive = true,
  }) async {
    materials[record.keyId] = IdentityKeyMaterial(
      record: record,
      ed25519PrivateKey: ed25519PrivateKey,
      x25519PrivateKey: x25519PrivateKey,
    );
    if (setActive) {
      activeKeyId = record.keyId;
    }
  }

  @override
  Future<void> writeAll({
    required List<IdentityKeyMaterial> materials,
    required String activeKeyId,
    String? serverDeviceId,
    bool replaceExisting = true,
  }) async {
    if (replaceExisting) {
      this.materials.clear();
    }
    for (final material in materials) {
      this.materials[material.record.keyId] = material;
    }
    this.activeKeyId = activeKeyId;
    this.serverDeviceId = serverDeviceId;
  }

  IdentityKeyMaterial _withServer(IdentityKeyMaterial material) {
    return IdentityKeyMaterial(
      record: material.record.copyWith(serverDeviceId: serverDeviceId),
      ed25519PrivateKey: material.ed25519PrivateKey,
      x25519PrivateKey: material.x25519PrivateKey,
    );
  }

  @override
  Future<IdentityKeyRecord?> detectLegacyKey() async => null;

  @override
  Future<void> bindLegacyKeyToUser() async {}

  @override
  Future<void> deleteLegacyKeyWithoutBinding() async {}
}

class InMemoryGroupKeyStore implements GroupKeyStore {
  final Map<String, GroupKeyRecord> _records = <String, GroupKeyRecord>{};

  String _key(String conversationId, int keyVersion) =>
      '$conversationId::$keyVersion';

  @override
  Future<void> write(GroupKeyRecord record) async {
    _records[_key(record.conversationId, record.keyVersion)] = record;
  }

  @override
  Future<GroupKeyRecord?> read({
    required String conversationId,
    required int keyVersion,
  }) async {
    return _records[_key(conversationId, keyVersion)];
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    _records.removeWhere((key, _) => key.startsWith('$conversationId::'));
  }
}

DevicePublicKeys publicDevice(IdentityKeyRecord record, String deviceId) {
  return DevicePublicKeys(
    keyId: record.keyId,
    deviceId: deviceId,
    identityPublicKey: record.identityPublicKey,
    identityAlgorithm: 'Ed25519',
    encryptionPublicKey: record.encryptionPublicKey,
    encryptionAlgorithm: 'X25519',
    publicFingerprint: record.fingerprint,
  );
}

void main() {
  test(
      'encryptMessage does not return plaintext and decryptMessage restores it',
      () async {
    final aliceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final bobManager = IdentityKeyManager(store: FakeIdentityKeyStore());

    await aliceManager.generateAndStore();
    await aliceManager.markUploaded('alice_device');
    await bobManager.generateAndStore();
    await bobManager.markUploaded('bob_device');

    final bobRecord = (await bobManager.read())!;
    final aliceCrypto = MessageCryptoService(identityKeyManager: aliceManager);
    final bobCrypto = MessageCryptoService(identityKeyManager: bobManager);
    const plaintext = 'hello encrypted MVP';

    final encrypted = await aliceCrypto.encryptMessage(
      plaintext: plaintext,
      senderUserId: 'alice_user',
      recipientUserId: 'bob_user',
      recipientDevice: publicDevice(bobRecord, 'bob_device'),
    );

    expect(encrypted.ciphertext, isNot(plaintext));
    expect(encrypted.ciphertext.contains(plaintext), isFalse);
    expect(jsonDecode(encrypted.headerJson), contains('senderKeyId'));
    expect(jsonDecode(encrypted.headerJson), contains('recipientKeyId'));

    final decrypted = await bobCrypto.decryptMessage(
      message: CiphertextMessage(
        id: 'msg_1',
        conversationId: 'conv_1',
        senderUserId: 'alice_user',
        senderDeviceId: 'alice_device',
        ciphertext: encrypted.ciphertext,
        nonce: encrypted.nonce,
        headerJson: encrypted.headerJson,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
      currentUserId: 'bob_user',
    );

    expect(decrypted.failed, isFalse);
    expect(decrypted.text, plaintext);
  });

  test('old messages decrypt with the private key version named in header',
      () async {
    final aliceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final bobStore = FakeIdentityKeyStore();
    final bobManager = IdentityKeyManager(store: bobStore);
    await aliceManager.generateAndStore();
    await aliceManager.markUploaded('alice_device');
    final oldBobRecord = await bobManager.generateAndStore();
    await bobManager.markUploaded('bob_device');

    final encrypted =
        await MessageCryptoService(identityKeyManager: aliceManager)
            .encryptMessage(
      plaintext: 'old message',
      senderUserId: 'alice_user',
      recipientUserId: 'bob_user',
      recipientDevice: publicDevice(
          oldBobRecord.copyWith(serverDeviceId: 'bob_device'), 'bob_device'),
    );

    final newBobRecord = await bobManager.generateAndStore();
    expect(newBobRecord.keyId, isNot(oldBobRecord.keyId));
    expect((await bobManager.read())?.keyId, newBobRecord.keyId);

    final decrypted = await MessageCryptoService(identityKeyManager: bobManager)
        .decryptMessage(
      message: CiphertextMessage(
        id: 'msg_1',
        conversationId: 'conv_1',
        senderUserId: 'alice_user',
        senderDeviceId: 'alice_device',
        ciphertext: encrypted.ciphertext,
        nonce: encrypted.nonce,
        headerJson: encrypted.headerJson,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
      currentUserId: 'bob_user',
    );

    expect(decrypted.text, 'old message');
    expect(decrypted.failed, isFalse);
  });

  test('new messages use the active key id in header', () async {
    final aliceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final bobManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await aliceManager.generateAndStore();
    await aliceManager.generateAndStore();
    await aliceManager.markUploaded('alice_device');
    await bobManager.generateAndStore();
    await bobManager.markUploaded('bob_device');
    final aliceActive = (await aliceManager.read())!;
    final bobActive = (await bobManager.read())!;

    final encrypted =
        await MessageCryptoService(identityKeyManager: aliceManager)
            .encryptMessage(
      plaintext: 'new message',
      senderUserId: 'alice_user',
      recipientUserId: 'bob_user',
      recipientDevice: publicDevice(bobActive, 'bob_device'),
    );
    final header = jsonDecode(encrypted.headerJson) as Map<String, dynamic>;

    expect(header['senderKeyId'], aliceActive.keyId);
    expect(header['recipientKeyId'], bobActive.keyId);
  });

  test('missing old private key fails closed with a local key warning',
      () async {
    final aliceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final bobStore = FakeIdentityKeyStore();
    final bobManager = IdentityKeyManager(store: bobStore);
    await aliceManager.generateAndStore();
    await aliceManager.markUploaded('alice_device');
    final oldBobRecord = await bobManager.generateAndStore();
    await bobManager.markUploaded('bob_device');

    final encrypted =
        await MessageCryptoService(identityKeyManager: aliceManager)
            .encryptMessage(
      plaintext: 'old message',
      senderUserId: 'alice_user',
      recipientUserId: 'bob_user',
      recipientDevice: publicDevice(
          oldBobRecord.copyWith(serverDeviceId: 'bob_device'), 'bob_device'),
    );
    await bobManager.generateAndStore();
    await bobManager.deleteKey(oldBobRecord.keyId);

    final decrypted = await MessageCryptoService(identityKeyManager: bobManager)
        .decryptMessage(
      message: CiphertextMessage(
        id: 'msg_1',
        conversationId: 'conv_1',
        senderUserId: 'alice_user',
        senderDeviceId: 'alice_device',
        ciphertext: encrypted.ciphertext,
        nonce: encrypted.nonce,
        headerJson: encrypted.headerJson,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
      currentUserId: 'bob_user',
    );

    expect(decrypted.failed, isTrue);
    expect(decrypted.text, '缺少对应本地私钥');
  });

  test('development placeholder messages remain visible as placeholders',
      () async {
    final crypto = MessageCryptoService(
        identityKeyManager: IdentityKeyManager(store: FakeIdentityKeyStore()));

    final decrypted = await crypto.decryptMessage(
      message: CiphertextMessage(
        id: 'msg_1',
        conversationId: 'conv_1',
        senderUserId: 'alice_user',
        senderDeviceId: 'alice_device',
        ciphertext: 'dev-placeholder-message-v1',
        nonce: 'nonce',
        headerJson: '{"kind":"development-placeholder"}',
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
      currentUserId: 'bob_user',
    );

    expect(decrypted.isPlaceholder, isTrue);
    expect(decrypted.text, '开发占位密文消息');
  });

  test('tampering message header conversationId/sender/nonce fails closed',
      () async {
    final aliceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final bobManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await aliceManager.generateAndStore();
    await aliceManager.markUploaded('alice_device');
    await bobManager.generateAndStore();
    await bobManager.markUploaded('bob_device');

    final bobRecord = (await bobManager.read())!;
    final encrypted =
        await MessageCryptoService(identityKeyManager: aliceManager)
            .encryptMessage(
      plaintext: 'payload',
      conversationId: 'conv_1',
      senderUserId: 'alice_user',
      recipientUserId: 'bob_user',
      recipientDevice: publicDevice(bobRecord, 'bob_device'),
    );

    final baseMessage = CiphertextMessage(
      id: 'msg_1',
      conversationId: 'conv_1',
      senderUserId: 'alice_user',
      senderDeviceId: 'alice_device',
      ciphertext: encrypted.ciphertext,
      nonce: encrypted.nonce,
      headerJson: encrypted.headerJson,
      createdAt: DateTime.fromMillisecondsSinceEpoch(1),
    );
    final bobCrypto = MessageCryptoService(identityKeyManager: bobManager);

    final wrongConversation = await bobCrypto.decryptMessage(
      message: CiphertextMessage(
        id: baseMessage.id,
        conversationId: 'conv_tampered',
        senderUserId: baseMessage.senderUserId,
        senderDeviceId: baseMessage.senderDeviceId,
        ciphertext: baseMessage.ciphertext,
        nonce: baseMessage.nonce,
        headerJson: baseMessage.headerJson,
        createdAt: baseMessage.createdAt,
        keyVersion: baseMessage.keyVersion,
        deletedAt: baseMessage.deletedAt,
      ),
      currentUserId: 'bob_user',
    );
    final wrongSender = await bobCrypto.decryptMessage(
      message: CiphertextMessage(
        id: baseMessage.id,
        conversationId: baseMessage.conversationId,
        senderUserId: 'mallory_user',
        senderDeviceId: baseMessage.senderDeviceId,
        ciphertext: baseMessage.ciphertext,
        nonce: baseMessage.nonce,
        headerJson: baseMessage.headerJson,
        createdAt: baseMessage.createdAt,
        keyVersion: baseMessage.keyVersion,
        deletedAt: baseMessage.deletedAt,
      ),
      currentUserId: 'bob_user',
    );
    final wrongDevice = await bobCrypto.decryptMessage(
      message: CiphertextMessage(
        id: baseMessage.id,
        conversationId: baseMessage.conversationId,
        senderUserId: baseMessage.senderUserId,
        senderDeviceId: 'mallory_device',
        ciphertext: baseMessage.ciphertext,
        nonce: baseMessage.nonce,
        headerJson: baseMessage.headerJson,
        createdAt: baseMessage.createdAt,
        keyVersion: baseMessage.keyVersion,
        deletedAt: baseMessage.deletedAt,
      ),
      currentUserId: 'bob_user',
    );
    final wrongNonce = await bobCrypto.decryptMessage(
      message: CiphertextMessage(
        id: baseMessage.id,
        conversationId: baseMessage.conversationId,
        senderUserId: baseMessage.senderUserId,
        senderDeviceId: baseMessage.senderDeviceId,
        ciphertext: baseMessage.ciphertext,
        nonce: 'tampered_nonce',
        headerJson: baseMessage.headerJson,
        createdAt: baseMessage.createdAt,
        keyVersion: baseMessage.keyVersion,
        deletedAt: baseMessage.deletedAt,
      ),
      currentUserId: 'bob_user',
    );

    expect(wrongConversation.failed, isTrue);
    expect(wrongSender.failed, isTrue);
    expect(wrongDevice.failed, isTrue);
    expect(wrongNonce.failed, isTrue);
  });

  test('group message decrypt fails when message keyVersion mismatches header',
      () async {
    final manager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await manager.generateAndStore();
    await manager.markUploaded('alice_device');
    final store = InMemoryGroupKeyStore();
    final crypto = MessageCryptoService(
      identityKeyManager: manager,
      groupKeyStore: store,
    );
    await store.write(
      GroupKeyRecord(
        conversationId: 'conv_group',
        keyVersion: 2,
        keyBytes: base64Url.encode(List<int>.filled(32, 7)).replaceAll('=', ''),
        createdAt: 1,
      ),
    );

    final encrypted = await crypto.encryptGroupMessage(
      plaintext: 'group payload',
      conversationId: 'conv_group',
      senderUserId: 'alice_user',
      senderDeviceId: 'alice_device',
      keyVersion: 2,
    );
    final decrypted = await crypto.decryptMessage(
      message: CiphertextMessage(
        id: 'msg_1',
        conversationId: 'conv_group',
        senderUserId: 'alice_user',
        senderDeviceId: 'alice_device',
        ciphertext: encrypted.ciphertext,
        nonce: encrypted.nonce,
        headerJson: encrypted.headerJson,
        keyVersion: 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1),
      ),
      currentUserId: 'alice_user',
    );

    expect(decrypted.failed, isTrue);
  });
}
