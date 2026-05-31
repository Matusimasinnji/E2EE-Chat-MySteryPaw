import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../features/conversations/data/conversation_dtos.dart';
import 'crypto_models.dart';
import 'group_key_store.dart';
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
    GroupKeyStore? groupKeyStore,
    X25519? keyExchange,
    Cipher? cipher,
    Hkdf? hkdf,
  })  : _identityKeyManager = identityKeyManager ?? IdentityKeyManager(),
        _groupKeyStore = groupKeyStore,
        _keyExchange = keyExchange ?? X25519(),
        _cipher = cipher ?? Chacha20.poly1305Aead(),
        _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static const version = 'dev-e2ee-v1';
  static const algorithm = 'X25519+ChaCha20Poly1305';
  static const groupMessageVersion = 'dev-group-e2ee-v1';
  static const groupMessageAlgorithm = 'GroupKey+HKDF+ChaCha20Poly1305';
  static const groupEnvelopeVersion = 'dev-group-key-envelope-v1';
  static const groupEnvelopeAlgorithm = 'X25519+HKDF+ChaCha20Poly1305';
  static const _keyDerivationSalt = 'e2ee-chat-message-key-dev-v1';
  static const _groupMessageKeySalt = 'e2ee-chat-group-message-key-dev-v1';
  static const _groupKeyWrapSalt = 'e2ee-chat-group-key-wrap-dev-v1';

  final IdentityKeyManager _identityKeyManager;
  final GroupKeyStore? _groupKeyStore;
  final X25519 _keyExchange;
  final Cipher _cipher;
  final Hkdf _hkdf;

  Future<EncryptedMessage> encryptMessage({
    required String plaintext,
    String? conversationId,
    String? clientMessageId,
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
    final nonce = _cipher.newNonce();
    final header = <String, Object>{
      'version': version,
      'algorithm': algorithm,
      if (conversationId != null) 'conversationId': conversationId,
      if (clientMessageId != null) 'clientMessageId': clientMessageId,
      'nonce': _base64UrlNoPadding(nonce),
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

    if (header['kind'] == 'email-import') {
      return _decryptLocalEmailImport(message.ciphertext, header);
    }

    if (header['version'] != version || header['algorithm'] != algorithm) {
      if (header['version'] == groupMessageVersion &&
          header['algorithm'] == groupMessageAlgorithm) {
        return _decryptGroupMessage(
          message: message,
          currentUserId: currentUserId,
          header: header,
        );
      }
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
    final headerConversationId = header['conversationId']?.toString();
    if ((headerConversationId != null &&
            headerConversationId != message.conversationId) ||
        header['senderUserId']?.toString() != message.senderUserId ||
        header['senderDeviceId']?.toString() != message.senderDeviceId ||
        header['nonce']?.toString() != message.nonce) {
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

  Future<List<GroupKeyEnvelopeRequest>> createGroupKeyEnvelopes({
    required String conversationId,
    required int keyVersion,
    required String senderUserId,
    required List<ConversationMemberKeys> members,
  }) async {
    final material = await _identityKeyManager.readMaterial();
    final senderDeviceId = material?.record.serverDeviceId;
    if (material == null || senderDeviceId == null || senderDeviceId.isEmpty) {
      throw StateError('Device keys have not been generated or uploaded.');
    }
    final store = _groupKeyStore;
    if (store == null) {
      throw StateError('Group key storage is not available.');
    }

    final groupKeyBytes = _randomBytes(32);
    await store.write(
      GroupKeyRecord(
        conversationId: conversationId,
        keyVersion: keyVersion,
        keyBytes: _base64UrlNoPadding(groupKeyBytes),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    final senderKeyPair = _x25519KeyPairFromMaterial(material);
    try {
      final envelopes = <GroupKeyEnvelopeRequest>[];
      final seenRecipients = <String>{};
      for (final member in members) {
        for (final device
            in member.devices.where((device) => device.isActive)) {
          final recipientKey =
              '${member.userId}:${device.deviceId}:${device.keyId}';
          if (!seenRecipients.add(recipientKey)) {
            continue;
          }
          final encryptedGroupKey = await _encryptGroupKeyForDevice(
            conversationId: conversationId,
            keyVersion: keyVersion,
            senderUserId: senderUserId,
            senderDeviceId: senderDeviceId,
            senderKeyId: material.record.keyId,
            senderEncryptionPublicKey: material.record.encryptionPublicKey,
            senderKeyPair: senderKeyPair,
            recipientDevice: device,
            groupKeyBytes: groupKeyBytes,
          );
          envelopes.add(
            GroupKeyEnvelopeRequest(
              recipientUserId: member.userId,
              recipientDeviceId: device.deviceId,
              recipientKeyId: device.keyId,
              encryptedGroupKey: encryptedGroupKey,
              algorithm: groupEnvelopeAlgorithm,
            ),
          );
        }
      }
      return envelopes;
    } finally {
      senderKeyPair.destroy();
    }
  }

  Future<void> importGroupKeyEnvelopes({
    required List<GroupKeyEnvelope> envelopes,
  }) async {
    final store = _groupKeyStore;
    if (store == null || envelopes.isEmpty) return;

    final activeMaterial = await _identityKeyManager.readMaterial();
    final localDeviceId = activeMaterial?.record.serverDeviceId;
    if (activeMaterial == null ||
        localDeviceId == null ||
        localDeviceId.isEmpty) {
      return;
    }

    for (final envelope in envelopes) {
      if (envelope.recipientDeviceId != localDeviceId) {
        continue;
      }
      final existing = await store.read(
        conversationId: envelope.conversationId,
        keyVersion: envelope.keyVersion,
      );
      if (existing != null) {
        continue;
      }
      final record = await _decryptGroupKeyEnvelope(
        envelope: envelope,
        activeMaterial: activeMaterial,
      );
      if (record != null) {
        await store.write(record);
      }
    }
  }

  Future<bool> hasGroupKey({
    required String conversationId,
    required int keyVersion,
  }) async {
    return _groupKeyStore
            ?.read(conversationId: conversationId, keyVersion: keyVersion)
            .then((record) => record != null) ??
        false;
  }

  Future<EncryptedMessage> encryptGroupMessage({
    required String plaintext,
    required String conversationId,
    required String senderUserId,
    required String senderDeviceId,
    required int keyVersion,
  }) async {
    final store = _groupKeyStore;
    if (store == null) {
      throw StateError('Group key storage is not available.');
    }
    final record = await store.read(
      conversationId: conversationId,
      keyVersion: keyVersion,
    );
    if (record == null) {
      throw StateError('Group key is missing or expired.');
    }

    final nonce = _cipher.newNonce();
    final header = <String, Object>{
      'version': groupMessageVersion,
      'algorithm': groupMessageAlgorithm,
      'conversationId': conversationId,
      'senderUserId': senderUserId,
      'senderDeviceId': senderDeviceId,
      'keyVersion': keyVersion,
      'nonce': _base64UrlNoPadding(nonce),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    final headerJson = jsonEncode(header);
    final messageKey = await _deriveGroupMessageKey(
      groupKeyBytes: _base64UrlDecode(record.keyBytes),
      conversationId: conversationId,
      keyVersion: keyVersion,
      nonce: nonce,
    );
    try {
      final secretBox = await _cipher.encrypt(
        utf8.encode(plaintext),
        secretKey: messageKey,
        nonce: nonce,
        aad: utf8.encode(headerJson),
      );
      return EncryptedMessage(
        ciphertext: _base64UrlNoPadding([
          ...secretBox.cipherText,
          ...secretBox.mac.bytes,
        ]),
        nonce: _base64UrlNoPadding(nonce),
        headerJson: headerJson,
      );
    } finally {
      messageKey.destroy();
    }
  }

  Future<DecryptedMessage> _decryptGroupMessage({
    required CiphertextMessage message,
    required String currentUserId,
    required Map<String, Object?> header,
  }) async {
    final conversationId = header['conversationId']?.toString();
    final senderUserId = header['senderUserId']?.toString();
    final senderDeviceId = header['senderDeviceId']?.toString();
    final keyVersion = int.tryParse(header['keyVersion'].toString());
    if (conversationId == null ||
        conversationId != message.conversationId ||
        senderUserId == null ||
        senderDeviceId == null ||
        keyVersion == null) {
      return const DecryptedMessage.failed();
    }
    if (senderUserId != message.senderUserId ||
        senderDeviceId != message.senderDeviceId ||
        keyVersion != message.keyVersion ||
        header['nonce']?.toString() != message.nonce) {
      return const DecryptedMessage.failed();
    }
    if (currentUserId != senderUserId &&
        message.senderUserId == currentUserId) {
      return const DecryptedMessage.failed();
    }

    final record = await _groupKeyStore?.read(
      conversationId: conversationId,
      keyVersion: keyVersion,
    );
    if (record == null) {
      return const DecryptedMessage.failed();
    }

    try {
      final nonce = _base64UrlDecode(message.nonce);
      final messageKey = await _deriveGroupMessageKey(
        groupKeyBytes: _base64UrlDecode(record.keyBytes),
        conversationId: conversationId,
        keyVersion: keyVersion,
        nonce: nonce,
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
          nonce: nonce,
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
    }
  }

  Future<String> _encryptGroupKeyForDevice({
    required String conversationId,
    required int keyVersion,
    required String senderUserId,
    required String senderDeviceId,
    required String senderKeyId,
    required String senderEncryptionPublicKey,
    required SimpleKeyPair senderKeyPair,
    required DevicePublicKeys recipientDevice,
    required List<int> groupKeyBytes,
  }) async {
    final nonce = _cipher.newNonce();
    final envelopeHeader = <String, Object>{
      'version': groupEnvelopeVersion,
      'algorithm': groupEnvelopeAlgorithm,
      'conversationId': conversationId,
      'keyVersion': keyVersion,
      'senderUserId': senderUserId,
      'senderDeviceId': senderDeviceId,
      'senderKeyId': senderKeyId,
      'senderEncryptionPublicKey': senderEncryptionPublicKey,
      'recipientDeviceId': recipientDevice.deviceId,
      'recipientKeyId': recipientDevice.keyId,
      'recipientEncryptionPublicKey': recipientDevice.encryptionPublicKey,
      'nonce': _base64UrlNoPadding(nonce),
    };
    final headerJson = jsonEncode(envelopeHeader);
    final wrappingKey = await _deriveGroupWrappingKey(
      keyPair: senderKeyPair,
      remotePublicKey:
          _x25519PublicKeyFromText(recipientDevice.encryptionPublicKey),
      conversationId: conversationId,
      keyVersion: keyVersion,
      localDeviceId: senderDeviceId,
      remoteDeviceId: recipientDevice.deviceId,
    );
    try {
      final secretBox = await _cipher.encrypt(
        groupKeyBytes,
        secretKey: wrappingKey,
        nonce: nonce,
        aad: utf8.encode(headerJson),
      );
      return jsonEncode({
        'header': envelopeHeader,
        'ciphertext': _base64UrlNoPadding([
          ...secretBox.cipherText,
          ...secretBox.mac.bytes,
        ]),
      });
    } finally {
      wrappingKey.destroy();
    }
  }

  Future<GroupKeyRecord?> _decryptGroupKeyEnvelope({
    required GroupKeyEnvelope envelope,
    required IdentityKeyMaterial activeMaterial,
  }) async {
    try {
      final decoded = jsonDecode(envelope.encryptedGroupKey);
      if (decoded is! Map<String, dynamic>) return null;
      final header = decoded['header'];
      final ciphertext = decoded['ciphertext']?.toString();
      if (header is! Map<String, dynamic> || ciphertext == null) return null;
      if (header['version'] != groupEnvelopeVersion ||
          header['algorithm'] != groupEnvelopeAlgorithm) {
        return null;
      }
      final senderPublicKey = header['senderEncryptionPublicKey']?.toString();
      final recipientDeviceId = header['recipientDeviceId']?.toString();
      final recipientKeyId = header['recipientKeyId']?.toString();
      final senderDeviceId = header['senderDeviceId']?.toString();
      if (senderPublicKey == null ||
          recipientDeviceId == null ||
          senderDeviceId == null ||
          recipientDeviceId != envelope.recipientDeviceId) {
        return null;
      }

      final material = recipientKeyId == null || recipientKeyId.isEmpty
          ? activeMaterial
          : await _identityKeyManager.readMaterialByKeyId(recipientKeyId);
      if (material == null) return null;

      final localKeyPair = _x25519KeyPairFromMaterial(material);
      try {
        final wrappingKey = await _deriveGroupWrappingKey(
          keyPair: localKeyPair,
          remotePublicKey: _x25519PublicKeyFromText(senderPublicKey),
          conversationId: envelope.conversationId,
          keyVersion: envelope.keyVersion,
          localDeviceId: recipientDeviceId,
          remoteDeviceId: senderDeviceId,
        );
        try {
          final ciphertextWithMac = _base64UrlDecode(ciphertext);
          if (ciphertextWithMac.length <= _cipher.macAlgorithm.macLength) {
            return null;
          }
          final macStart =
              ciphertextWithMac.length - _cipher.macAlgorithm.macLength;
          final groupKeyBytes = await _cipher.decrypt(
            SecretBox(
              ciphertextWithMac.sublist(0, macStart),
              nonce: _base64UrlDecode(header['nonce'].toString()),
              mac: Mac(ciphertextWithMac.sublist(macStart)),
            ),
            secretKey: wrappingKey,
            aad: utf8.encode(jsonEncode(header)),
          );
          return GroupKeyRecord(
            conversationId: envelope.conversationId,
            keyVersion: envelope.keyVersion,
            keyBytes: _base64UrlNoPadding(groupKeyBytes),
            createdAt: envelope.createdAt.millisecondsSinceEpoch,
          );
        } finally {
          wrappingKey.destroy();
        }
      } finally {
        localKeyPair.destroy();
      }
    } catch (_) {
      return null;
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

  Future<SecretKey> _deriveGroupMessageKey({
    required List<int> groupKeyBytes,
    required String conversationId,
    required int keyVersion,
    required List<int> nonce,
  }) {
    return _hkdf.deriveKey(
      secretKey: SecretKey(groupKeyBytes),
      nonce: utf8.encode(_groupMessageKeySalt),
      info: utf8.encode(
        '$groupMessageVersion|$conversationId|$keyVersion|${_base64UrlNoPadding(nonce)}',
      ),
    );
  }

  Future<SecretKey> _deriveGroupWrappingKey({
    required SimpleKeyPair keyPair,
    required SimplePublicKey remotePublicKey,
    required String conversationId,
    required int keyVersion,
    required String localDeviceId,
    required String remoteDeviceId,
  }) async {
    final sharedSecret = await _keyExchange.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: remotePublicKey,
    );
    try {
      final orderedDevices = [localDeviceId, remoteDeviceId]..sort();
      return await _hkdf.deriveKey(
        secretKey: sharedSecret,
        nonce: utf8.encode(_groupKeyWrapSalt),
        info: utf8.encode(
          '$groupEnvelopeVersion|$conversationId|$keyVersion|${orderedDevices.join('|')}',
        ),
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

  DecryptedMessage _decryptLocalEmailImport(
    String ciphertext,
    Map<String, Object?> header,
  ) {
    const prefix = 'email-import-local-dev-v1:';
    if (!ciphertext.startsWith(prefix)) {
      return const DecryptedMessage.failed();
    }
    try {
      final encoded = ciphertext.substring(prefix.length);
      final text = utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
      final cryptoMode = header['cryptoMode']?.toString();
      if (cryptoMode == 'localDevOnly') {
        return DecryptedMessage.plaintext('邮箱导入 / 本地开发密钥\n$text');
      }
      return DecryptedMessage.plaintext(text);
    } catch (_) {
      return const DecryptedMessage.failed();
    }
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String value) {
    return base64Url.decode(base64Url.normalize(value));
  }

  List<int> _randomBytes(int length) {
    final nonce = _cipher.newNonce();
    if (nonce.length >= length) {
      return nonce.take(length).toList(growable: false);
    }
    final chunks = <int>[...nonce];
    while (chunks.length < length) {
      chunks.addAll(_cipher.newNonce());
    }
    return chunks.take(length).toList(growable: false);
  }
}
