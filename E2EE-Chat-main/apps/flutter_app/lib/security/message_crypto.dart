import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../features/conversations/data/conversation_dtos.dart';
import 'crypto_models.dart';
import 'identity_key_manager.dart';

class DecryptedMessage {
  const DecryptedMessage.plaintext(this.text)
      : isPlaceholder = false,
        failed = false;

  const DecryptedMessage.placeholder()
      : text = '开发占位密文消息',
        isPlaceholder = true,
        failed = false;

  const DecryptedMessage.failed()
      : text = '消息无法解密',
        isPlaceholder = false,
        failed = true;

  const DecryptedMessage.missingLocalPrivateKey()
      : text = '缺少对应本地私钥',
        isPlaceholder = false,
        failed = true;

  final String text;
  final bool isPlaceholder;
  final bool failed;
}

class MessageCryptoService {
  MessageCryptoService({
    IdentityKeyManager? identityKeyManager,
    X25519? keyExchange,
    Cipher? cipher,
    Hkdf? hkdf,
  })  : _identityKeyManager = identityKeyManager ?? IdentityKeyManager(),
        _keyExchange = keyExchange ?? X25519(),
        _cipher = cipher ?? Chacha20.poly1305Aead(),
        _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static const version = 'dev-e2ee-v1';
  static const algorithm = 'X25519+ChaCha20Poly1305';
  static const _keyDerivationSalt = 'e2ee-chat-message-key-dev-v1';

  final IdentityKeyManager _identityKeyManager;
  final X25519 _keyExchange;
  final Cipher _cipher;
  final Hkdf _hkdf;

  Future<EncryptedMessage> encryptMessage({
    required String plaintext,
    required String senderUserId,
    required String recipientUserId,
    required DevicePublicKeys recipientDevice,
  }) async {
    final material = await _identityKeyManager.readMaterial();
    final senderDeviceId = material?.record.serverDeviceId;
    if (material == null || senderDeviceId == null || senderDeviceId.isEmpty) {
      throw StateError('Device keys have not been generated or uploaded.');
    }

    final senderKeyPair = _x25519KeyPairFromMaterial(material);
    final recipientPublicKey =
        _x25519PublicKeyFromText(recipientDevice.encryptionPublicKey);
    final createdAt = DateTime.now().millisecondsSinceEpoch;
    final header = <String, Object>{
      'version': version,
      'algorithm': algorithm,
      'senderUserId': senderUserId,
      'senderDeviceId': senderDeviceId,
      'senderKeyId': material.record.keyId,
      'recipientUserId': recipientUserId,
      'recipientDeviceId': recipientDevice.deviceId,
      'recipientKeyId': recipientDevice.keyId,
      'senderEncryptionPublicKey': material.record.encryptionPublicKey,
      'recipientEncryptionPublicKey': recipientDevice.encryptionPublicKey,
      'createdAt': createdAt,
    };
    final headerJson = jsonEncode(header);

    try {
      final messageKey = await _deriveMessageKey(
        keyPair: senderKeyPair,
        remotePublicKey: recipientPublicKey,
        senderDeviceId: senderDeviceId,
        recipientDeviceId: recipientDevice.deviceId,
      );
      try {
        final nonce = _cipher.newNonce();
        final secretBox = await _cipher.encrypt(
          utf8.encode(plaintext),
          secretKey: messageKey,
          nonce: nonce,
          aad: utf8.encode(headerJson),
        );

        final ciphertextWithMac = <int>[
          ...secretBox.cipherText,
          ...secretBox.mac.bytes,
        ];

        return EncryptedMessage(
          ciphertext: _base64UrlNoPadding(ciphertextWithMac),
          nonce: _base64UrlNoPadding(nonce),
          headerJson: headerJson,
        );
      } finally {
        messageKey.destroy();
      }
    } finally {
      senderKeyPair.destroy();
    }
  }

  Future<DecryptedMessage> decryptMessage({
    required CiphertextMessage message,
    required String currentUserId,
  }) async {
    final header = _tryParseHeader(message.headerJson);
    if (header == null) {
      return message.ciphertext.startsWith('dev-placeholder-message-v1')
          ? const DecryptedMessage.placeholder()
          : const DecryptedMessage.failed();
    }

    if (header['kind'] == 'development-placeholder') {
      return const DecryptedMessage.placeholder();
    }

    if (header['version'] != version || header['algorithm'] != algorithm) {
      return const DecryptedMessage.failed();
    }

    final activeMaterial = await _identityKeyManager.readMaterial();
    final localDeviceId = activeMaterial?.record.serverDeviceId;
    if (activeMaterial == null ||
        localDeviceId == null ||
        localDeviceId.isEmpty) {
      return const DecryptedMessage.failed();
    }

    final senderDeviceId = header['senderDeviceId']?.toString();
    final senderKeyId = header['senderKeyId']?.toString();
    final senderUserId = header['senderUserId']?.toString();
    final recipientUserId = header['recipientUserId']?.toString();
    final recipientDeviceId = header['recipientDeviceId']?.toString();
    final recipientKeyId = header['recipientKeyId']?.toString();
    final senderPublicKey = header['senderEncryptionPublicKey']?.toString();
    final recipientPublicKey =
        header['recipientEncryptionPublicKey']?.toString();
    if (senderDeviceId == null ||
        recipientDeviceId == null ||
        senderPublicKey == null ||
        recipientPublicKey == null) {
      return const DecryptedMessage.failed();
    }
    if (currentUserId != senderUserId && currentUserId != recipientUserId) {
      return const DecryptedMessage.failed();
    }

    final localKeyId = localDeviceId == senderDeviceId
        ? senderKeyId
        : localDeviceId == recipientDeviceId
            ? recipientKeyId
            : null;
    final remotePublicKeyText = localDeviceId == senderDeviceId
        ? recipientPublicKey
        : localDeviceId == recipientDeviceId
            ? senderPublicKey
            : null;
    if (remotePublicKeyText == null) {
      return const DecryptedMessage.failed();
    }

    final material = localKeyId == null || localKeyId.isEmpty
        ? activeMaterial
        : await _identityKeyManager.readMaterialByKeyId(localKeyId);
    if (material == null) {
      return const DecryptedMessage.missingLocalPrivateKey();
    }

    final localKeyPair = _x25519KeyPairFromMaterial(material);
    try {
      final messageKey = await _deriveMessageKey(
        keyPair: localKeyPair,
        remotePublicKey: _x25519PublicKeyFromText(remotePublicKeyText),
        senderDeviceId: senderDeviceId,
        recipientDeviceId: recipientDeviceId,
      );
      try {
        final ciphertextWithMac = _base64UrlDecode(message.ciphertext);
        if (ciphertextWithMac.length <= _cipher.macAlgorithm.macLength) {
          return const DecryptedMessage.failed();
        }
        final macStart =
            ciphertextWithMac.length - _cipher.macAlgorithm.macLength;
        final secretBox = SecretBox(
          ciphertextWithMac.sublist(0, macStart),
          nonce: _base64UrlDecode(message.nonce),
          mac: Mac(ciphertextWithMac.sublist(macStart)),
        );
        final clearBytes = await _cipher.decrypt(
          secretBox,
          secretKey: messageKey,
          aad: utf8.encode(message.headerJson),
        );
        return DecryptedMessage.plaintext(utf8.decode(clearBytes));
      } finally {
        messageKey.destroy();
      }
    } catch (_) {
      return const DecryptedMessage.failed();
    } finally {
      localKeyPair.destroy();
    }
  }

  Future<SecretKey> _deriveMessageKey({
    required SimpleKeyPair keyPair,
    required SimplePublicKey remotePublicKey,
    required String senderDeviceId,
    required String recipientDeviceId,
  }) async {
    final sharedSecret = await _keyExchange.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: remotePublicKey,
    );
    try {
      return await _hkdf.deriveKey(
        secretKey: sharedSecret,
        nonce: utf8.encode(_keyDerivationSalt),
        info: utf8.encode('$version|$senderDeviceId|$recipientDeviceId'),
      );
    } finally {
      sharedSecret.destroy();
    }
  }

  SimpleKeyPairData _x25519KeyPairFromMaterial(IdentityKeyMaterial material) {
    return SimpleKeyPairData(
      _base64UrlDecode(material.x25519PrivateKey),
      publicKey: _x25519PublicKeyFromText(material.record.encryptionPublicKey),
      type: KeyPairType.x25519,
    );
  }

  SimplePublicKey _x25519PublicKeyFromText(String value) {
    final encoded =
        value.startsWith('x25519:') ? value.substring('x25519:'.length) : value;
    return SimplePublicKey(
      _base64UrlDecode(encoded),
      type: KeyPairType.x25519,
    );
  }

  Map<String, Object?>? _tryParseHeader(String headerJson) {
    try {
      final parsed = jsonDecode(headerJson);
      if (parsed is Map<String, dynamic>) {
        return parsed;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String value) {
    return base64Url.decode(base64Url.normalize(value));
  }
}
