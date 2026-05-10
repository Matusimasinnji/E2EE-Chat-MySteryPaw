import 'package:cryptography/cryptography.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_app/security/key_backup_manager.dart';
import 'package:flutter_app/security/key_backup_models.dart';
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

KeyBackupManager backupManager(IdentityKeyManager manager) {
  return KeyBackupManager(
    identityKeyManager: manager,
    pbkdf2: Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 2,
      bits: 256,
    ),
    minimumIterations: 2,
  );
}

void main() {
  test('key backup export does not contain private key plaintext', () async {
    final store = FakeIdentityKeyStore();
    final manager = IdentityKeyManager(store: store);
    await manager.generateAndStore();
    final material = (await manager.readMaterial())!;

    final backup = await backupManager(manager).exportEncryptedBackup(
      'backup-password-123',
    );

    expect(backup.jsonText, contains('"version": "key-backup-v1"'));
    expect(backup.jsonText, isNot(contains('privateKey')));
    expect(backup.jsonText, isNot(contains('secretKey')));
    expect(backup.jsonText, isNot(contains('ed25519PrivateKey')));
    expect(backup.jsonText, isNot(contains('x25519PrivateKey')));
    expect(backup.jsonText, isNot(contains(material.ed25519PrivateKey)));
    expect(backup.jsonText, isNot(contains(material.x25519PrivateKey)));
  });

  test('key backup import restores key pair material', () async {
    final sourceStore = FakeIdentityKeyStore();
    final sourceManager = IdentityKeyManager(store: sourceStore);
    await sourceManager.generateAndStore();
    final sourceMaterial = (await sourceManager.readMaterial())!;
    final backup = await backupManager(sourceManager).exportEncryptedBackup(
      'backup-password-123',
    );

    final targetStore = FakeIdentityKeyStore();
    final targetManager = IdentityKeyManager(store: targetStore);
    final result = await backupManager(targetManager).importEncryptedBackup(
      backupJson: backup.jsonText,
      password: 'backup-password-123',
    );
    final restoredMaterial = (await targetManager.readMaterial())!;

    expect(result.publicFingerprint, sourceMaterial.record.fingerprint);
    expect(restoredMaterial.record.identityPublicKey,
        sourceMaterial.record.identityPublicKey);
    expect(restoredMaterial.record.encryptionPublicKey,
        sourceMaterial.record.encryptionPublicKey);
    expect(
        restoredMaterial.ed25519PrivateKey, sourceMaterial.ed25519PrivateKey);
    expect(restoredMaterial.x25519PrivateKey, sourceMaterial.x25519PrivateKey);
  });

  test('key backup export/import restores multiple key versions', () async {
    final sourceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    final first = await sourceManager.generateAndStore();
    final firstMaterial =
        (await sourceManager.readMaterialByKeyId(first.keyId))!;
    final second = await sourceManager.generateAndStore();
    await sourceManager.markUploaded('dev_1');
    final backup = await backupManager(sourceManager).exportEncryptedBackup(
      'backup-password-123',
    );

    final targetManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await backupManager(targetManager).importEncryptedBackup(
      backupJson: backup.jsonText,
      password: 'backup-password-123',
    );

    expect(await targetManager.readAll(), hasLength(2));
    expect((await targetManager.read())?.keyId, second.keyId);
    expect(
      (await targetManager.readMaterialByKeyId(first.keyId))?.x25519PrivateKey,
      firstMaterial.x25519PrivateKey,
    );
  });

  test('key backup import fails with a wrong password', () async {
    final sourceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await sourceManager.generateAndStore();
    final backup = await backupManager(sourceManager).exportEncryptedBackup(
      'backup-password-123',
    );

    final targetManager = IdentityKeyManager(store: FakeIdentityKeyStore());

    expect(
      () => backupManager(targetManager).importEncryptedBackup(
        backupJson: backup.jsonText,
        password: 'wrong-password',
      ),
      throwsA(isA<KeyBackupPasswordException>()),
    );
  });

  test('key backup import requires confirmation before overwriting local keys',
      () async {
    final sourceManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await sourceManager.generateAndStore();
    final backup = await backupManager(sourceManager).exportEncryptedBackup(
      'backup-password-123',
    );

    final targetManager = IdentityKeyManager(store: FakeIdentityKeyStore());
    await targetManager.generateAndStore();

    expect(
      () => backupManager(targetManager).importEncryptedBackup(
        backupJson: backup.jsonText,
        password: 'backup-password-123',
      ),
      throwsA(isA<KeyBackupOverwriteRequiredException>()),
    );
  });
}
