import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class IdentityKeyRecord {
  const IdentityKeyRecord({
    required this.keyId,
    required this.identityPublicKey,
    required this.encryptionPublicKey,
    required this.fingerprint,
    required this.createdAt,
    this.serverDeviceId,
  });

  final String keyId;
  final String identityPublicKey;
  final String encryptionPublicKey;
  final String fingerprint;
  final int createdAt;
  final String? serverDeviceId;

  bool get isUploaded => serverDeviceId != null && serverDeviceId!.isNotEmpty;

  IdentityKeyRecord copyWith({
    String? keyId,
    String? identityPublicKey,
    String? encryptionPublicKey,
    String? fingerprint,
    int? createdAt,
    String? serverDeviceId,
  }) {
    return IdentityKeyRecord(
      keyId: keyId ?? this.keyId,
      identityPublicKey: identityPublicKey ?? this.identityPublicKey,
      encryptionPublicKey: encryptionPublicKey ?? this.encryptionPublicKey,
      fingerprint: fingerprint ?? this.fingerprint,
      createdAt: createdAt ?? this.createdAt,
      serverDeviceId: serverDeviceId ?? this.serverDeviceId,
    );
  }
}

class IdentityKeyMaterial {
  const IdentityKeyMaterial({
    required this.record,
    required this.ed25519PrivateKey,
    required this.x25519PrivateKey,
  });

  final IdentityKeyRecord record;
  final String ed25519PrivateKey;
  final String x25519PrivateKey;
}

/// Simple storage interface for testing flexibility
abstract class SimpleSecureStorage {
  Future<void> write({required String key, required String value});
  Future<String?> read({required String key});
  Future<void> delete({required String key});
  Future<void> deleteAll();
  Future<Map<String, String>> readAll();
  Future<bool> containsKey({required String key});
}

/// Adapter to use FlutterSecureStorage with SimpleSecureStorage interface
class _FlutterSecureStorageAdapter implements SimpleSecureStorage {
  _FlutterSecureStorageAdapter(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();

  @override
  Future<Map<String, String>> readAll() => _storage.readAll();

  @override
  Future<bool> containsKey({required String key}) =>
      _storage.containsKey(key: key);
}

abstract class IdentityKeyStore {
  Future<IdentityKeyRecord?> read();

  Future<List<IdentityKeyRecord>> readAll();

  Future<IdentityKeyMaterial?> readMaterial();

  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId);

  Future<List<IdentityKeyMaterial>> readAllMaterials();

  Future<void> write({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
    bool setActive = true,
  });

  Future<void> writeAll({
    required List<IdentityKeyMaterial> materials,
    required String activeKeyId,
    String? serverDeviceId,
    bool replaceExisting = true,
  });

  Future<void> updateServerDeviceId(String serverDeviceId);

  Future<void> deleteKey(String keyId);

  Future<void> delete();

  /// Detects if there are legacy (non-user-isolated) keys in storage
  Future<IdentityKeyRecord?> detectLegacyKey();

  /// Binds legacy key to current user (migrate to user namespace)
  Future<void> bindLegacyKeyToUser();

  /// Deletes legacy key without binding
  Future<void> deleteLegacyKeyWithoutBinding();
}

class SecureIdentityKeyStore implements IdentityKeyStore {
  SecureIdentityKeyStore({
    FlutterSecureStorage? storage,
    SimpleSecureStorage? simpleStorage,
    String? userId,
  })  : _storage = simpleStorage ??
            (storage == null
                ? _FlutterSecureStorageAdapter(const FlutterSecureStorage())
                : _FlutterSecureStorageAdapter(storage)),
        _userId = userId;

  static const ed25519PrivateKeyKey = 'e2ee.identity.ed25519.privateKey';
  static const ed25519PublicKeyKey = 'e2ee.identity.ed25519.publicKey';
  static const x25519PrivateKeyKey = 'e2ee.identity.x25519.privateKey';
  static const x25519PublicKeyKey = 'e2ee.identity.x25519.publicKey';
  static const createdAtKey = 'e2ee.identity.createdAt';
  static const _fingerprintKey = 'e2ee.identity.fingerprint';
  static const _serverDeviceIdKey = 'e2ee.identity.serverDeviceId';
  static const _legacyMigratedKey = 'e2ee.identity.legacyMigrated';

  static const keyringIndexKey = 'e2ee.keyring.index';
  static const activeKeyIdKey = 'e2ee.keyring.activeKeyId';

  final SimpleSecureStorage _storage;
  final String? _userId;

  @override
  Future<IdentityKeyRecord?> read() async {
    final activeKeyId = await _activeKeyId();
    if (activeKeyId == null) {
      return null;
    }
    return _readRecord(activeKeyId);
  }

  @override
  Future<List<IdentityKeyRecord>> readAll() async {
    await _migrateLegacyIfNeeded();
    final keyIds = await _readIndex();
    final records = <IdentityKeyRecord>[];
    for (final keyId in keyIds) {
      final record = await _readRecord(keyId);
      if (record != null) {
        records.add(record);
      }
    }
    records.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    return records;
  }

  @override
  Future<IdentityKeyMaterial?> readMaterial() async {
    final activeKeyId = await _activeKeyId();
    if (activeKeyId == null) {
      return null;
    }
    return readMaterialByKeyId(activeKeyId);
  }

  @override
  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId) async {
    await _migrateLegacyIfNeeded();
    final record = await _readRecord(keyId);
    final ed25519PrivateKey =
        await _storage.read(key: _entryKey(keyId, 'ed25519.privateKey'));
    final x25519PrivateKey =
        await _storage.read(key: _entryKey(keyId, 'x25519.privateKey'));
    if (record == null ||
        ed25519PrivateKey == null ||
        x25519PrivateKey == null) {
      return null;
    }
    return IdentityKeyMaterial(
      record: record,
      ed25519PrivateKey: ed25519PrivateKey,
      x25519PrivateKey: x25519PrivateKey,
    );
  }

  @override
  Future<List<IdentityKeyMaterial>> readAllMaterials() async {
    await _migrateLegacyIfNeeded();
    final keyIds = await _readIndex();
    final materials = <IdentityKeyMaterial>[];
    for (final keyId in keyIds) {
      final material = await readMaterialByKeyId(keyId);
      if (material != null) {
        materials.add(material);
      }
    }
    materials.sort(
      (left, right) => right.record.createdAt.compareTo(left.record.createdAt),
    );
    return materials;
  }

  @override
  Future<void> write({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
    bool setActive = true,
  }) async {
    await _migrateLegacyIfNeeded();
    await _writeEntry(
      IdentityKeyMaterial(
        record: record,
        ed25519PrivateKey: ed25519PrivateKey,
        x25519PrivateKey: x25519PrivateKey,
      ),
    );
    await _addToIndex(record.keyId);
    if (setActive) {
      await _storage.write(key: _getActiveKeyIdKey(), value: record.keyId);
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
      await delete();
    } else {
      await _migrateLegacyIfNeeded();
    }

    for (final material in materials) {
      final importedServerDeviceId =
          material.record.keyId == activeKeyId ? serverDeviceId : null;
      await _writeEntry(
        IdentityKeyMaterial(
          record: IdentityKeyRecord(
            keyId: material.record.keyId,
            identityPublicKey: material.record.identityPublicKey,
            encryptionPublicKey: material.record.encryptionPublicKey,
            fingerprint: material.record.fingerprint,
            createdAt: material.record.createdAt,
            serverDeviceId: importedServerDeviceId,
          ),
          ed25519PrivateKey: material.ed25519PrivateKey,
          x25519PrivateKey: material.x25519PrivateKey,
        ),
      );
    }
    await _writeIndex(materials.map((material) => material.record.keyId));
    await _storage.write(key: _getActiveKeyIdKey(), value: activeKeyId);
    // Note: serverDeviceId should be part of the material records, not stored globally
    // This is handled during import by ensuring records have the correct serverDeviceId
  }

  @override
  Future<void> updateServerDeviceId(String serverDeviceId) async {
    final activeKeyId = await _activeKeyId();
    if (activeKeyId == null) {
      throw StateError('Identity key has not been generated.');
    }
    return _storage.write(
      key: _entryKey(activeKeyId, 'serverDeviceId'),
      value: serverDeviceId,
    );
  }

  @override
  Future<void> deleteKey(String keyId) async {
    await _deleteEntry(keyId);
    final remaining = (await _readIndex()).where((id) => id != keyId).toList();
    await _writeIndex(remaining);
    final activeKeyId = await _storage.read(key: _getActiveKeyIdKey());
    if (activeKeyId == keyId) {
      if (remaining.isEmpty) {
        await _storage.delete(key: _getActiveKeyIdKey());
      } else {
        await _storage.write(key: _getActiveKeyIdKey(), value: remaining.first);
      }
    }
  }

  @override
  Future<void> delete() async {
    final keyIds = await _readIndex();
    for (final keyId in keyIds) {
      await _deleteEntry(keyId);
    }
    await _storage.delete(key: _getKeyringIndexKey());
    await _storage.delete(key: _getActiveKeyIdKey());
    await _deleteLegacy();
  }

  Future<String?> _activeKeyId() async {
    await _migrateLegacyIfNeeded();
    final activeKeyId = await _storage.read(key: _getActiveKeyIdKey());
    if (activeKeyId != null && activeKeyId.isNotEmpty) {
      return activeKeyId;
    }
    final keyIds = await _readIndex();
    if (keyIds.isEmpty) {
      return null;
    }
    await _storage.write(key: _getActiveKeyIdKey(), value: keyIds.first);
    return keyIds.first;
  }

  Future<IdentityKeyRecord?> _readRecord(String keyId) async {
    final identityPublicKey =
        await _storage.read(key: _entryKey(keyId, 'ed25519.publicKey'));
    final encryptionPublicKey =
        await _storage.read(key: _entryKey(keyId, 'x25519.publicKey'));
    final createdAt = int.tryParse(
      await _storage.read(key: _entryKey(keyId, 'createdAt')) ?? '',
    );
    final fingerprint =
        await _storage.read(key: _entryKey(keyId, 'publicFingerprint'));
    if (identityPublicKey == null ||
        encryptionPublicKey == null ||
        createdAt == null ||
        fingerprint == null) {
      return null;
    }
    return IdentityKeyRecord(
      keyId: keyId,
      identityPublicKey: identityPublicKey,
      encryptionPublicKey: encryptionPublicKey,
      fingerprint: fingerprint,
      createdAt: createdAt,
      serverDeviceId:
          await _storage.read(key: _entryKey(keyId, 'serverDeviceId')),
    );
  }

  Future<void> _writeEntry(IdentityKeyMaterial material) async {
    final keyId = material.record.keyId;
    await _storage.write(
      key: _entryKey(keyId, 'ed25519.privateKey'),
      value: material.ed25519PrivateKey,
    );
    await _storage.write(
      key: _entryKey(keyId, 'ed25519.publicKey'),
      value: material.record.identityPublicKey,
    );
    await _storage.write(
      key: _entryKey(keyId, 'x25519.privateKey'),
      value: material.x25519PrivateKey,
    );
    await _storage.write(
      key: _entryKey(keyId, 'x25519.publicKey'),
      value: material.record.encryptionPublicKey,
    );
    await _storage.write(
      key: _entryKey(keyId, 'publicFingerprint'),
      value: material.record.fingerprint,
    );
    await _storage.write(
      key: _entryKey(keyId, 'createdAt'),
      value: material.record.createdAt.toString(),
    );
    if (material.record.serverDeviceId != null &&
        material.record.serverDeviceId!.isNotEmpty) {
      await _storage.write(
        key: _entryKey(keyId, 'serverDeviceId'),
        value: material.record.serverDeviceId!,
      );
    }
  }

  Future<void> _deleteEntry(String keyId) async {
    await _storage.delete(key: _entryKey(keyId, 'ed25519.privateKey'));
    await _storage.delete(key: _entryKey(keyId, 'ed25519.publicKey'));
    await _storage.delete(key: _entryKey(keyId, 'x25519.privateKey'));
    await _storage.delete(key: _entryKey(keyId, 'x25519.publicKey'));
    await _storage.delete(key: _entryKey(keyId, 'publicFingerprint'));
    await _storage.delete(key: _entryKey(keyId, 'createdAt'));
    await _storage.delete(key: _entryKey(keyId, 'serverDeviceId'));
  }

  Future<List<String>> _readIndex() async {
    final raw = await _storage.read(key: _getKeyringIndexKey());
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .where((keyId) => keyId.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }

  Future<void> _writeIndex(Iterable<String> keyIds) {
    final unique = <String>[];
    for (final keyId in keyIds) {
      if (keyId.isNotEmpty && !unique.contains(keyId)) {
        unique.add(keyId);
      }
    }
    return _storage.write(
        key: _getKeyringIndexKey(), value: jsonEncode(unique));
  }

  Future<void> _addToIndex(String keyId) async {
    final keyIds = await _readIndex();
    await _writeIndex([keyId, ...keyIds.where((id) => id != keyId)]);
  }

  Future<void> _migrateLegacyIfNeeded() async {
    final existingIndex = await _readIndex();
    if (existingIndex.isNotEmpty) {
      return;
    }
    if (await _storage.read(key: _legacyMigratedKey) == 'true') {
      return;
    }

    final identityPublicKey = await _storage.read(key: ed25519PublicKeyKey);
    final encryptionPublicKey = await _storage.read(key: x25519PublicKeyKey);
    final ed25519PrivateKey = await _storage.read(key: ed25519PrivateKeyKey);
    final x25519PrivateKey = await _storage.read(key: x25519PrivateKeyKey);
    final createdAt =
        int.tryParse(await _storage.read(key: createdAtKey) ?? '');
    if (identityPublicKey == null ||
        encryptionPublicKey == null ||
        ed25519PrivateKey == null ||
        x25519PrivateKey == null ||
        createdAt == null) {
      return;
    }

    final fingerprint = await _storage.read(key: _fingerprintKey) ??
        _fingerprintText(identityPublicKey);
    final keyId = keyIdFromFingerprint(fingerprint, createdAt);

    // Read old global serverDeviceId if it exists
    final oldServerDeviceId = await _storage.read(key: _serverDeviceIdKey);

    await _writeEntry(
      IdentityKeyMaterial(
        record: IdentityKeyRecord(
          keyId: keyId,
          identityPublicKey: identityPublicKey,
          encryptionPublicKey: encryptionPublicKey,
          fingerprint: fingerprint,
          createdAt: createdAt,
          serverDeviceId: oldServerDeviceId,
        ),
        ed25519PrivateKey: ed25519PrivateKey,
        x25519PrivateKey: x25519PrivateKey,
      ),
    );
    await _writeIndex([keyId]);
    await _storage.write(key: _getActiveKeyIdKey(), value: keyId);
    await _deleteLegacy();
  }

  Future<void> _deleteLegacy() async {
    await _storage.delete(key: ed25519PrivateKeyKey);
    await _storage.delete(key: ed25519PublicKeyKey);
    await _storage.delete(key: x25519PrivateKeyKey);
    await _storage.delete(key: x25519PublicKeyKey);
    await _storage.delete(key: createdAtKey);
    await _storage.delete(key: _fingerprintKey);
    await _storage.delete(key: _serverDeviceIdKey);
    await _storage.write(key: _legacyMigratedKey, value: 'true');
  }

  String _entryKey(String keyId, String suffix) {
    if (_userId != null) {
      return 'e2ee.user.$_userId.keyring.$keyId.$suffix';
    }
    return 'e2ee.keyring.$keyId.$suffix';
  }

  String _getKeyringIndexKey() {
    if (_userId != null) {
      return 'e2ee.user.$_userId.keyring.index';
    }
    return keyringIndexKey;
  }

  String _getActiveKeyIdKey() {
    if (_userId != null) {
      return 'e2ee.user.$_userId.keyring.activeKeyId';
    }
    return activeKeyIdKey;
  }

  String _fingerprintText(String publicKey) {
    final encoded = publicKey.startsWith('ed25519:')
        ? publicKey.substring('ed25519:'.length)
        : publicKey;
    final publicKeyBytes = _decodePublicKeyBytes(encoded);
    final digest = sha256.convert(publicKeyBytes).bytes.take(12);
    return digest
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(':')
        .toUpperCase();
  }

  List<int> _decodePublicKeyBytes(String encoded) {
    try {
      return _base64UrlDecode(encoded);
    } on FormatException {
      return utf8.encode(encoded);
    }
  }

  /// Detects if there are legacy (non-user-isolated) keys in storage
  /// Returns the legacy key record if found, null otherwise
  @override
  Future<IdentityKeyRecord?> detectLegacyKey() async {
    // Only check for legacy keys if we have a userId (i.e., user is logged in)
    if (_userId == null) {
      return null;
    }

    // Check if there are keys in the old global namespace
    final legacyIndex = await _readLegacyIndex();
    if (legacyIndex.isEmpty) {
      return null;
    }

    // Read the first legacy key (there should typically only be one)
    final legacyKeyId = legacyIndex.first;
    return _readLegacyRecord(legacyKeyId);
  }

  /// Binds legacy key to current user (migrates to user namespace)
  @override
  Future<void> bindLegacyKeyToUser() async {
    if (_userId == null) {
      throw StateError('Cannot bind legacy key: user not authenticated');
    }

    final legacyRecord = await detectLegacyKey();
    if (legacyRecord == null) {
      return; // No legacy key to bind
    }

    // Read the private key material from legacy storage
    final ed25519PrivateKey = await _storage.read(key: ed25519PrivateKeyKey);
    final x25519PrivateKey = await _storage.read(key: x25519PrivateKeyKey);

    if (ed25519PrivateKey == null || x25519PrivateKey == null) {
      return; // Incomplete legacy key, skip binding
    }

    // Write to user-namespaced storage
    await _writeEntry(
      IdentityKeyMaterial(
        record: legacyRecord,
        ed25519PrivateKey: ed25519PrivateKey,
        x25519PrivateKey: x25519PrivateKey,
      ),
    );
    await _addToIndex(legacyRecord.keyId);

    // Make it active
    await _storage.write(key: _getActiveKeyIdKey(), value: legacyRecord.keyId);

    // Delete legacy entries
    await _deleteLegacy();
  }

  /// Deletes legacy key without binding
  @override
  Future<void> deleteLegacyKeyWithoutBinding() async {
    await _deleteLegacy();
  }

  /// Read legacy key index from global storage (for migration detection)
  Future<List<String>> _readLegacyIndex() async {
    final raw = await _storage.read(key: keyringIndexKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .where((keyId) => keyId.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }

  /// Read a key from legacy storage
  Future<IdentityKeyRecord?> _readLegacyRecord(String keyId) async {
    final identityPublicKey =
        await _storage.read(key: 'e2ee.keyring.$keyId.ed25519.publicKey');
    final encryptionPublicKey =
        await _storage.read(key: 'e2ee.keyring.$keyId.x25519.publicKey');
    final createdAt = int.tryParse(
      await _storage.read(key: 'e2ee.keyring.$keyId.createdAt') ?? '',
    );
    final fingerprint =
        await _storage.read(key: 'e2ee.keyring.$keyId.publicFingerprint');
    if (identityPublicKey == null ||
        encryptionPublicKey == null ||
        createdAt == null ||
        fingerprint == null) {
      return null;
    }
    return IdentityKeyRecord(
      keyId: keyId,
      identityPublicKey: identityPublicKey,
      encryptionPublicKey: encryptionPublicKey,
      fingerprint: fingerprint,
      createdAt: createdAt,
      serverDeviceId: await _storage.read(key: _serverDeviceIdKey),
    );
  }
}

class IdentityKeyManager {
  IdentityKeyManager({
    IdentityKeyStore? store,
    Ed25519? signingAlgorithm,
    X25519? encryptionAlgorithm,
  })  : _store = store ?? SecureIdentityKeyStore(),
        _signingAlgorithm = signingAlgorithm ?? Ed25519(),
        _encryptionAlgorithm = encryptionAlgorithm ?? X25519();

  final IdentityKeyStore _store;
  final Ed25519 _signingAlgorithm;
  final X25519 _encryptionAlgorithm;

  Future<IdentityKeyRecord?> read() {
    return _store.read();
  }

  Future<List<IdentityKeyRecord>> readAll() {
    return _store.readAll();
  }

  Future<IdentityKeyMaterial?> readMaterial() {
    return _store.readMaterial();
  }

  Future<IdentityKeyMaterial?> readMaterialByKeyId(String keyId) {
    return _store.readMaterialByKeyId(keyId);
  }

  Future<List<IdentityKeyMaterial>> readAllMaterials() {
    return _store.readAllMaterials();
  }

  String canonicalDeviceKeyPayload({
    required String keyId,
    required String? deviceId,
    required String identityPublicKey,
    required String encryptionPublicKey,
    required String identityAlgorithm,
    required String encryptionAlgorithm,
    required int createdAt,
  }) =>
      [
        keyId,
        deviceId ?? '',
        identityPublicKey,
        encryptionPublicKey,
        identityAlgorithm,
        encryptionAlgorithm,
        createdAt.toString(),
      ].join('\n');

  Future<String> signDeviceKeyUpload({
    required IdentityKeyMaterial material,
    required String? deviceId,
  }) async {
    final publicKey = SimplePublicKey(
      _decodeKeyText(material.record.identityPublicKey, 'ed25519:'),
      type: KeyPairType.ed25519,
    );
    final keyPair = SimpleKeyPairData(
      _base64UrlDecode(material.ed25519PrivateKey),
      publicKey: publicKey,
      type: KeyPairType.ed25519,
    );
    try {
      final payload = canonicalDeviceKeyPayload(
        keyId: material.record.keyId,
        deviceId: deviceId,
        identityPublicKey: material.record.identityPublicKey,
        encryptionPublicKey: material.record.encryptionPublicKey,
        identityAlgorithm: 'Ed25519',
        encryptionAlgorithm: 'X25519',
        createdAt: material.record.createdAt,
      );
      final signature =
          await _signingAlgorithm.sign(utf8.encode(payload), keyPair: keyPair);
      return _base64UrlNoPadding(signature.bytes);
    } finally {
      keyPair.destroy();
    }
  }

  Future<bool> verifyDeviceKeySignature({
    required String keyId,
    required String? deviceId,
    required String identityPublicKey,
    required String encryptionPublicKey,
    required String identityAlgorithm,
    required String encryptionAlgorithm,
    required int createdAt,
    required String keySignature,
    required String publicFingerprint,
  }) async {
    if (identityAlgorithm != 'Ed25519' || encryptionAlgorithm != 'X25519') {
      return false;
    }
    final identityPublicKeyBytes =
        _decodeKeyText(identityPublicKey, 'ed25519:');
    if (_fingerprint(identityPublicKeyBytes) != publicFingerprint) {
      return false;
    }
    final payload = canonicalDeviceKeyPayload(
      keyId: keyId,
      deviceId: deviceId,
      identityPublicKey: identityPublicKey,
      encryptionPublicKey: encryptionPublicKey,
      identityAlgorithm: identityAlgorithm,
      encryptionAlgorithm: encryptionAlgorithm,
      createdAt: createdAt,
    );
    return _signingAlgorithm.verify(
      utf8.encode(payload),
      signature: Signature(
        _base64UrlDecode(keySignature),
        publicKey: SimplePublicKey(
          identityPublicKeyBytes,
          type: KeyPairType.ed25519,
        ),
      ),
    );
  }

  Future<String> signIdentityPayload(String payload) async {
    final material = await _store.readMaterial();
    if (material == null) {
      throw StateError('Identity key has not been generated.');
    }
    final publicKey = SimplePublicKey(
      _decodeKeyText(material.record.identityPublicKey, 'ed25519:'),
      type: KeyPairType.ed25519,
    );
    final keyPair = SimpleKeyPairData(
      _base64UrlDecode(material.ed25519PrivateKey),
      publicKey: publicKey,
      type: KeyPairType.ed25519,
    );
    try {
      final signature =
          await _signingAlgorithm.sign(utf8.encode(payload), keyPair: keyPair);
      return _base64UrlNoPadding(signature.bytes);
    } finally {
      keyPair.destroy();
    }
  }

  Future<bool> verifyIdentityPayloadSignature({
    required String identityPublicKey,
    required String payload,
    required String signature,
  }) {
    return _signingAlgorithm.verify(
      utf8.encode(payload),
      signature: Signature(
        _base64UrlDecode(signature),
        publicKey: SimplePublicKey(
          _decodeKeyText(identityPublicKey, 'ed25519:'),
          type: KeyPairType.ed25519,
        ),
      ),
    );
  }

  Future<IdentityKeyRecord> generateAndStore() async {
    final signingKeyPair = await _signingAlgorithm.newKeyPair();
    final encryptionKeyPair = await _encryptionAlgorithm.newKeyPair();

    try {
      final signingPrivateKeyBytes =
          await signingKeyPair.extractPrivateKeyBytes();
      final signingPublicKey = await signingKeyPair.extractPublicKey();
      final encryptionPrivateKeyBytes =
          await encryptionKeyPair.extractPrivateKeyBytes();
      final encryptionPublicKey = await encryptionKeyPair.extractPublicKey();
      final identityPublicKeyText =
          'ed25519:${_base64UrlNoPadding(signingPublicKey.bytes)}';
      final encryptionPublicKeyText =
          'x25519:${_base64UrlNoPadding(encryptionPublicKey.bytes)}';
      final createdAt = DateTime.now().millisecondsSinceEpoch;
      final fingerprint = _fingerprint(signingPublicKey.bytes);
      final record = IdentityKeyRecord(
        keyId: keyIdFromFingerprint(fingerprint, createdAt),
        identityPublicKey: identityPublicKeyText,
        encryptionPublicKey: encryptionPublicKeyText,
        fingerprint: fingerprint,
        createdAt: createdAt,
      );

      await _store.write(
        ed25519PrivateKey: _base64UrlNoPadding(signingPrivateKeyBytes),
        x25519PrivateKey: _base64UrlNoPadding(encryptionPrivateKeyBytes),
        record: record,
      );
      return (await _store.read()) ?? record;
    } finally {
      signingKeyPair.destroy();
      encryptionKeyPair.destroy();
    }
  }

  Future<IdentityKeyRecord> markUploaded(String serverDeviceId) async {
    final record = await _store.read();
    if (record == null) {
      throw StateError('Device keys have not been generated.');
    }

    await _store.updateServerDeviceId(serverDeviceId);
    return record.copyWith(serverDeviceId: serverDeviceId);
  }

  /// Clears the serverDeviceId for the currently active key
  /// Used when upload fails due to device not found and we need to retry
  Future<void> clearServerDeviceId() async {
    final record = await _store.read();
    if (record == null) {
      return;
    }
    await _store.updateServerDeviceId('');
  }

  Future<IdentityKeyRecord> storeImportedMaterial({
    required String ed25519PrivateKey,
    required String x25519PrivateKey,
    required IdentityKeyRecord record,
  }) async {
    await _store.write(
      ed25519PrivateKey: ed25519PrivateKey,
      x25519PrivateKey: x25519PrivateKey,
      record: record,
    );
    return record;
  }

  Future<IdentityKeyRecord> storeImportedKeyring({
    required List<IdentityKeyMaterial> materials,
    required String activeKeyId,
    String? serverDeviceId,
  }) async {
    if (materials.isEmpty) {
      throw StateError('Key backup does not contain any device keys.');
    }
    if (!materials.any((material) => material.record.keyId == activeKeyId)) {
      throw StateError('Key backup active key is missing.');
    }
    final sanitizedMaterials = materials
        .map(
          (material) => IdentityKeyMaterial(
            record: IdentityKeyRecord(
              keyId: material.record.keyId,
              identityPublicKey: material.record.identityPublicKey,
              encryptionPublicKey: material.record.encryptionPublicKey,
              fingerprint: material.record.fingerprint,
              createdAt: material.record.createdAt,
              serverDeviceId:
                  material.record.keyId == activeKeyId ? serverDeviceId : null,
            ),
            ed25519PrivateKey: material.ed25519PrivateKey,
            x25519PrivateKey: material.x25519PrivateKey,
          ),
        )
        .toList(growable: false);
    await _store.writeAll(
      materials: sanitizedMaterials,
      activeKeyId: activeKeyId,
      serverDeviceId: serverDeviceId,
    );
    final active = await _store.read();
    if (active == null) {
      throw StateError('Imported keyring could not be read.');
    }
    return active;
  }

  Future<void> deleteKey(String keyId) {
    return _store.deleteKey(keyId);
  }

  Future<void> delete() {
    return _store.delete();
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _fingerprint(List<int> publicKeyBytes) {
    final digest = sha256.convert(publicKeyBytes).bytes.take(12);
    return digest
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(':')
        .toUpperCase();
  }

  List<int> _decodeKeyText(String value, String prefix) {
    final encoded =
        value.startsWith(prefix) ? value.substring(prefix.length) : value;
    return _base64UrlDecode(encoded);
  }
}

String keyIdFromFingerprint(String fingerprint, int createdAt) {
  final normalized = fingerprint.replaceAll(':', '').toLowerCase();
  return 'key_${createdAt}_$normalized';
}

List<int> _base64UrlDecode(String value) {
  return base64Url.decode(base64Url.normalize(value));
}
