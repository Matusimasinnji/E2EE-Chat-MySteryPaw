import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';

import 'identity_key_manager.dart';
import 'key_backup_models.dart';

class KeyBackupManager {
  KeyBackupManager({
    IdentityKeyManager? identityKeyManager,
    Cipher? cipher,
    Pbkdf2? pbkdf2,
    int? minimumIterations,
  })  : _identityKeyManager = identityKeyManager ?? IdentityKeyManager(),
        _cipher = cipher ?? AesGcm.with256bits(),
        _minimumIterations = minimumIterations ?? iterations,
        _pbkdf2 = pbkdf2 ??
            Pbkdf2(
              macAlgorithm: Hmac.sha256(),
              iterations: iterations,
              bits: 256,
            );

  static const version = 'key-backup-v1';
  static const appName = 'e2ee-chat';
  static const iterations = 310000;
  static const kdfName = 'PBKDF2-HMAC-SHA256';
  static const cipherName = 'AES-GCM-256';

  final IdentityKeyManager _identityKeyManager;
  final Cipher _cipher;
  final Pbkdf2 _pbkdf2;
  final int _minimumIterations;

  Future<KeyBackupExport> exportEncryptedBackup(String password) async {
    if (password.length < 12) {
      throw ArgumentError('Backup password must be at least 12 characters.');
    }

    final activeMaterial = await _identityKeyManager.readMaterial();
    final materials = await _identityKeyManager.readAllMaterials();
    if (activeMaterial == null || materials.isEmpty) {
      throw StateError('Device keys have not been generated.');
    }

    final salt = SecretKeyData.random(length: 16).bytes;
    final nonce = _cipher.newNonce();
    final createdAt = DateTime.now().millisecondsSinceEpoch;
    final payload = <String, Object?>{
      'activeKeyId': activeMaterial.record.keyId,
      if (activeMaterial.record.serverDeviceId != null)
        'deviceId': activeMaterial.record.serverDeviceId,
      'keys': materials
          .map(
            (material) => <String, Object?>{
              'keyId': material.record.keyId,
              'ed25519PrivateKey': material.ed25519PrivateKey,
              'ed25519PublicKey': material.record.identityPublicKey,
              'x25519PrivateKey': material.x25519PrivateKey,
              'x25519PublicKey': material.record.encryptionPublicKey,
              'publicFingerprint': material.record.fingerprint,
              'createdAt': material.record.createdAt,
            },
          )
          .toList(growable: false),
    };
    final passwordKey = await _derivePasswordKey(password, salt);
    try {
      final secretBox = await _cipher.encrypt(
        utf8.encode(jsonEncode(payload)),
        secretKey: passwordKey,
        nonce: nonce,
        aad: utf8.encode('$version|$appName'),
      );
      final ciphertextWithMac = <int>[
        ...secretBox.cipherText,
        ...secretBox.mac.bytes,
      ];
      final backup = EncryptedKeyBackup(
        version: version,
        app: appName,
        kdf: KeyBackupKdf(
          name: kdfName,
          iterations: _pbkdf2.iterations,
          salt: _base64UrlNoPadding(salt),
        ),
        cipher: KeyBackupCipher(
          name: cipherName,
          nonce: _base64UrlNoPadding(nonce),
        ),
        ciphertext: _base64UrlNoPadding(ciphertextWithMac),
        createdAt: createdAt,
        publicFingerprint: activeMaterial.record.fingerprint,
      );
      return KeyBackupExport(
        fileName: 'e2ee-chat-key-backup-${_dateStamp(DateTime.now())}.json',
        jsonText: const JsonEncoder.withIndent('  ').convert(backup.toJson()),
        publicFingerprint: backup.publicFingerprint,
      );
    } finally {
      passwordKey.destroy();
    }
  }

  Future<KeyBackupImportResult> importEncryptedBackup({
    required String backupJson,
    required String password,
    bool allowOverwrite = false,
  }) async {
    final existing = await _identityKeyManager.read();
    if (existing != null && !allowOverwrite) {
      throw const KeyBackupOverwriteRequiredException();
    }

    late final EncryptedKeyBackup backup;
    try {
      final decoded = jsonDecode(backupJson);
      if (decoded is! Map<String, dynamic>) {
        throw const KeyBackupFormatException();
      }
      backup = EncryptedKeyBackup.fromJson(decoded);
    } catch (_) {
      throw const KeyBackupFormatException();
    }

    if (backup.version != version ||
        backup.app != appName ||
        backup.kdf.name != kdfName ||
        backup.kdf.iterations < _minimumIterations ||
        backup.cipher.name != cipherName) {
      throw const KeyBackupFormatException();
    }

    final passwordKey = await _derivePasswordKey(
      password,
      _base64UrlDecode(backup.kdf.salt),
    );
    try {
      final ciphertextWithMac = _base64UrlDecode(backup.ciphertext);
      if (ciphertextWithMac.length <= _cipher.macAlgorithm.macLength) {
        throw const KeyBackupPasswordException();
      }
      final macStart =
          ciphertextWithMac.length - _cipher.macAlgorithm.macLength;
      final clearBytes = await _cipher.decrypt(
        SecretBox(
          ciphertextWithMac.sublist(0, macStart),
          nonce: _base64UrlDecode(backup.cipher.nonce),
          mac: Mac(ciphertextWithMac.sublist(macStart)),
        ),
        secretKey: passwordKey,
        aad: utf8.encode('$version|$appName'),
      );
      final payload = jsonDecode(utf8.decode(clearBytes));
      if (payload is! Map<String, dynamic>) {
        throw const KeyBackupFormatException();
      }

      final materials = _parseKeyringPayload(payload);
      if (materials.isEmpty) {
        throw const KeyBackupFormatException();
      }
      for (final material in materials) {
        if (!await _isValidImportedMaterial(material)) {
          throw const KeyBackupFormatException();
        }
      }

      final activeKeyId =
          payload['activeKeyId']?.toString() ?? materials.first.record.keyId;
      final activeMaterial = materials.firstWhere(
        (material) => material.record.keyId == activeKeyId,
        orElse: () => materials.first,
      );
      await _identityKeyManager.storeImportedKeyring(
        materials: materials,
        activeKeyId: activeMaterial.record.keyId,
        serverDeviceId: payload['deviceId']?.toString(),
      );

      return KeyBackupImportResult(
        publicFingerprint: activeMaterial.record.fingerprint,
      );
    } on KeyBackupFormatException {
      rethrow;
    } on KeyBackupPasswordException {
      rethrow;
    } catch (_) {
      throw const KeyBackupPasswordException();
    } finally {
      passwordKey.destroy();
    }
  }

  Future<SecretKey> _derivePasswordKey(String password, List<int> salt) {
    return _pbkdf2.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
  }

  String _fingerprintFromPublicKey(String publicKey) {
    final encoded = publicKey.startsWith('ed25519:')
        ? publicKey.substring('ed25519:'.length)
        : publicKey;
    final digest = sha256.convert(_base64UrlDecode(encoded)).bytes.take(12);
    return digest
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(':')
        .toUpperCase();
  }

  List<IdentityKeyMaterial> _parseKeyringPayload(Map<String, dynamic> payload) {
    final keys = payload['keys'];
    if (keys is List) {
      return keys
          .whereType<Map<String, dynamic>>()
          .map(_parseKeyMaterial)
          .whereType<IdentityKeyMaterial>()
          .toList(growable: false);
    }

    final material = _parseKeyMaterial(payload);
    return material == null ? const [] : [material];
  }

  IdentityKeyMaterial? _parseKeyMaterial(Map<String, dynamic> json) {
    final ed25519PrivateKey = json['ed25519PrivateKey']?.toString();
    final ed25519PublicKey = json['ed25519PublicKey']?.toString();
    final x25519PrivateKey = json['x25519PrivateKey']?.toString();
    final x25519PublicKey = json['x25519PublicKey']?.toString();
    final createdAt = int.tryParse(json['createdAt'].toString());
    if (ed25519PrivateKey == null ||
        ed25519PublicKey == null ||
        x25519PrivateKey == null ||
        x25519PublicKey == null ||
        createdAt == null) {
      return null;
    }

    final fingerprint = json['publicFingerprint']?.toString() ??
        _fingerprintFromPublicKey(ed25519PublicKey);
    final keyId = json['keyId']?.toString() ??
        keyIdFromFingerprint(fingerprint, createdAt);
    return IdentityKeyMaterial(
      record: IdentityKeyRecord(
        keyId: keyId,
        identityPublicKey: ed25519PublicKey,
        encryptionPublicKey: x25519PublicKey,
        fingerprint: fingerprint,
        createdAt: createdAt,
      ),
      ed25519PrivateKey: ed25519PrivateKey,
      x25519PrivateKey: x25519PrivateKey,
    );
  }

  Future<bool> _isValidImportedMaterial(IdentityKeyMaterial material) async {
    try {
      final ed25519Public = await Ed25519()
          .newKeyPairFromSeed(_base64UrlDecode(material.ed25519PrivateKey))
          .then((keyPair) => keyPair.extractPublicKey());
      final x25519Public = await X25519()
          .newKeyPairFromSeed(_base64UrlDecode(material.x25519PrivateKey))
          .then((keyPair) => keyPair.extractPublicKey());
      final expectedIdentityPublicKey =
          'ed25519:${_base64UrlNoPadding(ed25519Public.bytes)}';
      final expectedEncryptionPublicKey =
          'x25519:${_base64UrlNoPadding(x25519Public.bytes)}';
      return material.record.identityPublicKey == expectedIdentityPublicKey &&
          material.record.encryptionPublicKey == expectedEncryptionPublicKey &&
          _fingerprintFromPublicKey(material.record.identityPublicKey) ==
              material.record.fingerprint;
    } catch (_) {
      return false;
    }
  }

  String _dateStamp(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year$month$day';
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String value) {
    return base64Url.decode(base64Url.normalize(value));
  }
}
