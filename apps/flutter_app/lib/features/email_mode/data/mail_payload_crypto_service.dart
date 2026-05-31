import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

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
    Random? random,
  })  : _algorithm = algorithm ?? AesGcm.with256bits(),
        _random = random ?? Random.secure();

  static const localDevCipherSuite = 'local-dev-only-aes256gcm-ed25519';
  static const localDevWarning =
      'local-dev-only: this key is only for local development preview and '
      'must not be used for real secure communication.';
  static const _ciphertextVersion = 'v1';
  static const _aadText = 'E2EE_CHAT_MAIL_LOCAL_DEV_ONLY_PAYLOAD_V1';

  final AesGcm _algorithm;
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

  SecretKey _localDevKey(String userId) {
    final digest = sha256.convert(
      utf8.encode('E2EE_CHAT_MAIL_LOCAL_DEV_ONLY_V1\n$userId'),
    );
    return SecretKey(digest.bytes);
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String input) {
    return base64Url.decode(base64Url.normalize(input));
  }
}
