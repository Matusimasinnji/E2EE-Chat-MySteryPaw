import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:cryptography/cryptography.dart';

import 'crypto_models.dart';

class CryptoAdapter {
  const CryptoAdapter();

  static final Cipher _cipher = Chacha20.poly1305Aead();
  static final Random _secureRandom = Random.secure();
  static final Map<String, Uint8List> _identityPrivateKeys =
      <String, Uint8List>{};
  static final Map<String, Uint8List> _messageKeys = <String, Uint8List>{};
  static final Map<String, Uint8List> _attachmentKeys = <String, Uint8List>{};

  Future<IdentityKeyPair> generateIdentityKeyPair() async {
    final privateKey = _randomBytes(32);
    final publicKey = digest.sha256.convert(privateKey).bytes;
    final privateKeyHandle = 'memory:${_newKeyId()}';
    _identityPrivateKeys[privateKeyHandle] = privateKey;
    return IdentityKeyPair(
      publicKey: 'dev-adapter:${_base64UrlNoPadding(publicKey)}',
      privateKeyHandle: privateKeyHandle,
    );
  }

  Future<EncryptedMessage> encryptMessage({
    required String plaintext,
    required String conversationId,
    required String senderDeviceId,
    required List<String> recipientPublicKeys,
  }) async {
    if (recipientPublicKeys.isEmpty) {
      throw StateError('At least one recipient public key is required.');
    }
    final keyId = _newKeyId();
    final keyBytes = _randomBytes(32);
    final nonce = _cipher.newNonce();
    final header = <String, Object>{
      'version': 'dev-crypto-adapter-v1',
      'algorithm': 'ChaCha20Poly1305+LocalKeyCache',
      'conversationId': conversationId,
      'senderDeviceId': senderDeviceId,
      'recipientPublicKeys': recipientPublicKeys,
      'keyId': keyId,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    final headerJson = jsonEncode(header);
    final secretBox = await _cipher.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(keyBytes),
      nonce: nonce,
      aad: utf8.encode(headerJson),
    );
    _messageKeys[keyId] = keyBytes;
    final ciphertextWithMac = Uint8List.fromList([
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);
    return EncryptedMessage(
      ciphertext: _base64UrlNoPadding(ciphertextWithMac),
      nonce: _base64UrlNoPadding(nonce),
      headerJson: headerJson,
    );
  }

  Future<Uint8List> decryptMessage({
    required EncryptedMessage encryptedMessage,
    required String conversationId,
  }) async {
    final header = _decodeHeader(encryptedMessage.headerJson);
    _validateHeader(header, conversationId);
    final keyId = header['keyId']?.toString();
    final keyBytes = keyId == null ? null : _messageKeys[keyId];
    if (keyBytes == null) {
      throw StateError('Missing local message key.');
    }
    return _decryptCiphertext(
      ciphertext: _base64UrlDecode(encryptedMessage.ciphertext),
      nonce: _base64UrlDecode(encryptedMessage.nonce),
      keyBytes: keyBytes,
      headerJson: encryptedMessage.headerJson,
    );
  }

  Future<EncryptedAttachment> encryptAttachment({
    required Uint8List plaintext,
    required String conversationId,
  }) async {
    final keyId = _newKeyId();
    final keyBytes = _randomBytes(32);
    final nonce = _cipher.newNonce();
    final header = <String, Object>{
      'version': 'dev-crypto-adapter-v1',
      'algorithm': 'ChaCha20Poly1305+LocalKeyCache',
      'conversationId': conversationId,
      'keyId': keyId,
      'originalSize': plaintext.length,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    };
    final headerJson = jsonEncode(header);
    final secretBox = await _cipher.encrypt(
      plaintext,
      secretKey: SecretKey(keyBytes),
      nonce: nonce,
      aad: utf8.encode(headerJson),
    );
    _attachmentKeys[keyId] = keyBytes;
    final ciphertextWithMac = Uint8List.fromList([
      ...secretBox.cipherText,
      ...secretBox.mac.bytes,
    ]);
    return EncryptedAttachment(
      bytes: ciphertextWithMac,
      nonce: _base64UrlNoPadding(nonce),
      headerJson: headerJson,
      ciphertextSha256: digest.sha256.convert(ciphertextWithMac).toString(),
    );
  }

  Future<Uint8List> decryptAttachment({
    required EncryptedAttachment encryptedAttachment,
    required String conversationId,
  }) async {
    final actualHash =
        digest.sha256.convert(encryptedAttachment.bytes).toString();
    if (actualHash.toLowerCase() !=
        encryptedAttachment.ciphertextSha256.toLowerCase()) {
      throw StateError('Attachment integrity check failed.');
    }
    final header = _decodeHeader(encryptedAttachment.headerJson);
    _validateHeader(header, conversationId);
    final keyId = header['keyId']?.toString();
    final keyBytes = keyId == null ? null : _attachmentKeys[keyId];
    if (keyBytes == null) {
      throw StateError('Missing local attachment key.');
    }
    return _decryptCiphertext(
      ciphertext: encryptedAttachment.bytes,
      nonce: _base64UrlDecode(encryptedAttachment.nonce),
      keyBytes: keyBytes,
      headerJson: encryptedAttachment.headerJson,
    );
  }

  static Uint8List _randomBytes(int length) => Uint8List.fromList(
        List<int>.generate(length, (_) => _secureRandom.nextInt(256)),
      );

  static String _newKeyId() => _base64UrlNoPadding(_randomBytes(18));

  static Map<String, dynamic> _decodeHeader(String headerJson) {
    final decoded = jsonDecode(headerJson);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Invalid encrypted payload header.');
    }
    return decoded;
  }

  static void _validateHeader(
    Map<String, dynamic> header,
    String conversationId,
  ) {
    if (header['version'] != 'dev-crypto-adapter-v1' ||
        header['algorithm'] != 'ChaCha20Poly1305+LocalKeyCache' ||
        header['conversationId'] != conversationId) {
      throw StateError('Encrypted payload header does not match context.');
    }
  }

  static Future<Uint8List> _decryptCiphertext({
    required Uint8List ciphertext,
    required List<int> nonce,
    required Uint8List keyBytes,
    required String headerJson,
  }) async {
    final macLength = _cipher.macAlgorithm.macLength;
    if (ciphertext.length <= macLength) {
      throw StateError('Invalid encrypted payload.');
    }
    final macStart = ciphertext.length - macLength;
    final clearBytes = await _cipher.decrypt(
      SecretBox(
        ciphertext.sublist(0, macStart),
        nonce: nonce,
        mac: Mac(ciphertext.sublist(macStart)),
      ),
      secretKey: SecretKey(keyBytes),
      aad: utf8.encode(headerJson),
    );
    return Uint8List.fromList(clearBytes);
  }
}

String _base64UrlNoPadding(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

Uint8List _base64UrlDecode(String value) =>
    Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
