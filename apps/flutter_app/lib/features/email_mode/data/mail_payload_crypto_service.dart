import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../../../security/identity_key_manager.dart';
import '../../conversations/data/conversation_dtos.dart';

class MailPayloadCipherResult {
  const MailPayloadCipherResult({
    required this.payloadCiphertext,
    required this.payloadNonce,
  });

  final String payloadCiphertext;
  final String payloadNonce;
}

class MailPayloadCryptoService {
  MailPayloadCryptoService({
    AesGcm? algorithm,
    X25519? keyExchange,
    Hkdf? hkdf,
    Random? random,
  })  : _algorithm = algorithm ?? AesGcm.with256bits(),
        _keyExchange = keyExchange ?? X25519(),
        _hkdf = hkdf ?? Hkdf(hmac: Hmac.sha256(), outputLength: 32),
        _random = random ?? Random.secure();

  static const localDevCipherSuite = 'local-dev-only-aes256gcm-ed25519';
  static const deviceCipherSuite = 'x25519-mail-payload-aes256gcm-ed25519';
  static const conversationKeyCipherSuite =
      'conversation-key-aes256gcm-ed25519';
  static const localDevWarning =
      'local-dev-only: this key is only for local development preview and '
      'must not be used for real secure communication.';
  static const _ciphertextVersion = 'v1';
  static const _aadText = 'E2EE_CHAT_MAIL_LOCAL_DEV_ONLY_PAYLOAD_V1';
  static const _devicePayloadAad = 'E2EE_CHAT_MAIL_DEVICE_PAYLOAD_V1';
  static const _conversationPayloadAad =
      'E2EE_CHAT_MAIL_CONVERSATION_PAYLOAD_V1';

  final AesGcm _algorithm;
  final X25519 _keyExchange;
  final Hkdf _hkdf;
  final Random _random;

  Future<MailPayloadCipherResult> encryptLocalDev({
    required String userId,
    required String cleartext,
  }) async {
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final secretBox = await _algorithm.encrypt(
      utf8.encode(cleartext),
      secretKey: _localDevKey(userId),
      nonce: nonce,
      aad: utf8.encode(_aadText),
    );
    return MailPayloadCipherResult(
      payloadCiphertext: [
        _ciphertextVersion,
        _base64UrlNoPadding(secretBox.cipherText),
        _base64UrlNoPadding(secretBox.mac.bytes),
      ].join('.'),
      payloadNonce: _base64UrlNoPadding(secretBox.nonce),
    );
  }

  Future<String> decryptLocalDev({
    required String userId,
    required String payloadCiphertext,
    required String payloadNonce,
  }) async {
    final parts = payloadCiphertext.split('.');
    if (parts.length != 3 || parts.first != _ciphertextVersion) {
      throw const FormatException('Invalid payload ciphertext format.');
    }
    final clearBytes = await _algorithm.decrypt(
      SecretBox(
        _base64UrlDecode(parts[1]),
        nonce: _base64UrlDecode(payloadNonce),
        mac: Mac(_base64UrlDecode(parts[2])),
      ),
      secretKey: _localDevKey(userId),
      aad: utf8.encode(_aadText),
    );
    return utf8.decode(clearBytes);
  }

  Future<MailPayloadCipherResult> encryptForDevice({
    required String cleartext,
    required String senderUserId,
    required String recipientUserId,
    required IdentityKeyMaterial material,
    required DevicePublicKeys recipientDevice,
  }) async {
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final header = <String, Object?>{
      'version': 'v1',
      'algorithm': deviceCipherSuite,
      'senderUserId': senderUserId,
      'senderDeviceId': senderDeviceId,
      'senderKeyId': material.record.keyId,
      'senderIdentityPublicKey': material.record.identityPublicKey,
      'senderEncryptionPublicKey': material.record.encryptionPublicKey,
      'recipientUserId': recipientUserId,
      'recipientDeviceId': recipientDevice.deviceId,
      'recipientKeyId': recipientDevice.keyId,
      'recipientEncryptionPublicKey': recipientDevice.encryptionPublicKey,
      'nonce': _base64UrlNoPadding(nonce),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    final headerJson = jsonEncode(header);
    final localKeyPair = _x25519KeyPairFromMaterial(material);
    try {
      final key = await _deriveDevicePayloadKey(
        keyPair: localKeyPair,
        remotePublicKey: _x25519PublicKeyFromText(
          recipientDevice.encryptionPublicKey,
        ),
        senderDeviceId: senderDeviceId,
        recipientDeviceId: recipientDevice.deviceId,
      );
      try {
        final box = await _algorithm.encrypt(
          utf8.encode(cleartext),
          secretKey: key,
          nonce: nonce,
          aad: utf8.encode(headerJson),
        );
        return MailPayloadCipherResult(
          payloadCiphertext: _base64UrlNoPadding(
            utf8.encode(jsonEncode({
              'header': header,
              'ciphertext': _base64UrlNoPadding(box.cipherText),
              'mac': _base64UrlNoPadding(box.mac.bytes),
            })),
          ),
          payloadNonce: _base64UrlNoPadding(nonce),
        );
      } finally {
        key.destroy();
      }
    } finally {
      localKeyPair.destroy();
    }
  }

  Map<String, dynamic>? tryReadDevicePayloadHeader(String payloadCiphertext) {
    try {
      final decoded = jsonDecode(utf8.decode(_base64UrlDecode(
        payloadCiphertext,
      )));
      if (decoded is! Map<String, dynamic>) return null;
      final header = decoded['header'];
      return header is Map<String, dynamic> ? header : null;
    } catch (_) {
      return null;
    }
  }

  Future<String> decryptForDevice({
    required IdentityKeyMaterial material,
    required String payloadCiphertext,
    required String payloadNonce,
  }) async {
    final decoded = jsonDecode(utf8.decode(_base64UrlDecode(
      payloadCiphertext,
    )));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid device payload.');
    }
    final header = decoded['header'];
    if (header is! Map<String, dynamic>) {
      throw const FormatException('Missing device payload header.');
    }
    if (header['algorithm'] != deviceCipherSuite) {
      throw const FormatException('Unsupported device payload cipher suite.');
    }
    final localDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    if (header['recipientDeviceId']?.toString() != localDeviceId) {
      throw const FormatException('This key package is not for this device.');
    }
    if (header['nonce']?.toString() != payloadNonce) {
      throw const FormatException('Device payload nonce mismatch.');
    }
    final senderPublicKey = header['senderEncryptionPublicKey']?.toString();
    if (senderPublicKey == null || senderPublicKey.isEmpty) {
      throw const FormatException('Missing sender encryption public key.');
    }
    final localKeyPair = _x25519KeyPairFromMaterial(material);
    try {
      final key = await _deriveDevicePayloadKey(
        keyPair: localKeyPair,
        remotePublicKey: _x25519PublicKeyFromText(senderPublicKey),
        senderDeviceId: header['senderDeviceId'].toString(),
        recipientDeviceId: localDeviceId,
      );
      try {
        final clear = await _algorithm.decrypt(
          SecretBox(
            _base64UrlDecode(decoded['ciphertext'].toString()),
            nonce: _base64UrlDecode(payloadNonce),
            mac: Mac(_base64UrlDecode(decoded['mac'].toString())),
          ),
          secretKey: key,
          aad: utf8.encode(jsonEncode(header)),
        );
        return utf8.decode(clear);
      } finally {
        key.destroy();
      }
    } finally {
      localKeyPair.destroy();
    }
  }

  Future<MailPayloadCipherResult> encryptWithConversationKey({
    required String cleartext,
    required String conversationId,
    required int keyVersion,
    required String keyBytes,
  }) async {
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final aad = _conversationAad(conversationId, keyVersion, nonce);
    final box = await _algorithm.encrypt(
      utf8.encode(cleartext),
      secretKey: SecretKey(_base64UrlDecode(keyBytes)),
      nonce: nonce,
      aad: utf8.encode(aad),
    );
    return MailPayloadCipherResult(
      payloadCiphertext: [
        _ciphertextVersion,
        _base64UrlNoPadding(box.cipherText),
        _base64UrlNoPadding(box.mac.bytes),
      ].join('.'),
      payloadNonce: _base64UrlNoPadding(nonce),
    );
  }

  Future<String> decryptWithConversationKey({
    required String keyBytes,
    required String conversationId,
    required int keyVersion,
    required String payloadCiphertext,
    required String payloadNonce,
  }) async {
    final parts = payloadCiphertext.split('.');
    if (parts.length != 3 || parts.first != _ciphertextVersion) {
      throw const FormatException('Invalid conversation payload format.');
    }
    final nonce = _base64UrlDecode(payloadNonce);
    final clear = await _algorithm.decrypt(
      SecretBox(
        _base64UrlDecode(parts[1]),
        nonce: nonce,
        mac: Mac(_base64UrlDecode(parts[2])),
      ),
      secretKey: SecretKey(_base64UrlDecode(keyBytes)),
      aad: utf8.encode(_conversationAad(conversationId, keyVersion, nonce)),
    );
    return utf8.decode(clear);
  }

  SecretKey _localDevKey(String userId) {
    final digest = crypto.sha256.convert(
      utf8.encode('E2EE_CHAT_MAIL_LOCAL_DEV_ONLY_V1\n$userId'),
    );
    return SecretKey(digest.bytes);
  }

  Future<SecretKey> _deriveDevicePayloadKey({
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
      return _hkdf.deriveKey(
        secretKey: sharedSecret,
        nonce: utf8.encode(_devicePayloadAad),
        info: utf8.encode('$senderDeviceId|$recipientDeviceId'),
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

  String _conversationAad(
    String conversationId,
    int keyVersion,
    List<int> nonce,
  ) {
    return '$_conversationPayloadAad|$conversationId|$keyVersion|${_base64UrlNoPadding(nonce)}';
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String input) {
    return base64Url.decode(base64Url.normalize(input));
  }
}
