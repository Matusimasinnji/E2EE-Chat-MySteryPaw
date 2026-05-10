import 'dart:convert';

import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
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
}
