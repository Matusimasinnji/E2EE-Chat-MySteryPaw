import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeIdentityKeyStore implements IdentityKeyStore {
  final materials = <String, IdentityKeyMaterial>{};
  String? activeKeyId;
  String? serverDeviceId;

  String? get ed25519PrivateKey =>
      activeKeyId == null ? null : materials[activeKeyId]?.ed25519PrivateKey;
  String? get x25519PrivateKey =>
      activeKeyId == null ? null : materials[activeKeyId]?.x25519PrivateKey;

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
  Future<IdentityKeyRecord?> read() async {
    return (await readMaterial())?.record;
  }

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
      throw StateError('Identity key has not been generated.');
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
  Future<IdentityKeyRecord?> detectLegacyKey() async {
    // Fake implementation: always return null for now
    return null;
  }

  @override
  Future<void> bindLegacyKeyToUser() async {
    // Fake implementation: no-op
  }

  @override
  Future<void> deleteLegacyKeyWithoutBinding() async {
    // Fake implementation: no-op
  }
}

void main() {
  test(
      'IdentityKeyManager stores private key material only in the secure store adapter',
      () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);

    final record = await manager.generateAndStore();

    expect(record.keyId, startsWith('key_'));
    expect(record.identityPublicKey, startsWith('ed25519:'));
    expect(record.encryptionPublicKey, startsWith('x25519:'));
    expect(record.fingerprint.split(':'), hasLength(12));
    expect(store.ed25519PrivateKey, isNotNull);
    expect(store.x25519PrivateKey, isNotNull);
    expect(store.ed25519PrivateKey, isNot(record.identityPublicKey));
    expect(store.x25519PrivateKey, isNot(record.encryptionPublicKey));
  });

  test('generating a new key keeps old private key material in keyring',
      () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);

    final first = await manager.generateAndStore();
    final firstMaterial = await manager.readMaterialByKeyId(first.keyId);
    final second = await manager.generateAndStore();

    expect(second.keyId, isNot(first.keyId));
    expect((await manager.read())?.keyId, second.keyId);
    expect(await manager.readAll(), hasLength(2));
    expect(await manager.readMaterialByKeyId(first.keyId), isNotNull);
    expect(
      (await manager.readMaterialByKeyId(first.keyId))?.x25519PrivateKey,
      firstMaterial?.x25519PrivateKey,
    );
  });

  test(
      'IdentityKeyManager can mark an uploaded public key and delete local key material',
      () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);

    await manager.generateAndStore();
    final uploaded = await manager.markUploaded('dev_1');
    expect(uploaded.serverDeviceId, 'dev_1');

    await manager.delete();
    expect(await manager.read(), isNull);
    expect(store.ed25519PrivateKey, isNull);
    expect(store.x25519PrivateKey, isNull);
  });

  test('clearServerDeviceId removes deviceId from active key', () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);

    await manager.generateAndStore();
    await manager.markUploaded('dev_1');
    expect(store.serverDeviceId, 'dev_1');

    await manager.clearServerDeviceId();
    expect(store.serverDeviceId, '');
  });

  test(
      'storeImportedKeyring does not preserve old serverDeviceId from backup',
      () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);

    final record = IdentityKeyRecord(
      keyId: 'imported_key_1',
      identityPublicKey: 'ed25519:test',
      encryptionPublicKey: 'x25519:test',
      fingerprint: 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55',
      createdAt: 1000,
      serverDeviceId: 'old_device_id', // This should not be preserved
    );
    final material = IdentityKeyMaterial(
      record: record,
      ed25519PrivateKey: 'private_ed_test',
      x25519PrivateKey: 'private_x_test',
    );

    // When we call storeImportedKeyring without serverDeviceId param,
    // the old deviceId should not be stored
    await manager.storeImportedKeyring(
      materials: [material],
      activeKeyId: 'imported_key_1',
      serverDeviceId: null, // Don't pass the old serverDeviceId
    );

    final stored = await manager.read();
    expect(stored?.serverDeviceId, isNull);
  });
}

