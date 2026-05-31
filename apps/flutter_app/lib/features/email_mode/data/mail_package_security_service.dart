import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

import '../../../security/identity_key_manager.dart';
import 'mail_package_codec.dart';
import 'mail_package_models.dart';

class MailPackageSecurityService {
  MailPackageSecurityService({
    MailPackageCodec? codec,
    Ed25519? signingAlgorithm,
    Random? random,
  })  : _codec = codec ?? MailPackageCodec(),
        _signingAlgorithm = signingAlgorithm ?? Ed25519(),
        _random = random ?? Random.secure();

  final MailPackageCodec _codec;
  final Ed25519 _signingAlgorithm;
  final Random _random;

  int createdAtBucket(
    int timestampMs, {
    Duration bucketSize = const Duration(hours: 6),
  }) {
    final sizeMs = bucketSize.inMilliseconds;
    if (sizeMs <= 0) {
      throw ArgumentError.value(bucketSize, 'bucketSize');
    }
    return timestampMs - timestampMs % sizeMs;
  }

  String newPackageId() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return 'pkg_${_base64UrlNoPadding(bytes)}';
  }

  String routingHint({
    required String routingSecret,
    required String conversationId,
    required int epochBucket,
  }) {
    return _hmacHint(
      secret: routingSecret,
      message: 'mail-routing-hint\n$conversationId\n$epochBucket',
    );
  }

  String keyHint({
    required String conversationSecret,
    required int keyVersion,
  }) {
    return _hmacHint(
      secret: conversationSecret,
      message: 'mail-key-hint-v$keyVersion',
    );
  }

  Future<MailPackageEnvelope> signEnvelope({
    required IdentityKeyMaterial material,
    required String packageId,
    required String routingHint,
    required String keyHint,
    required int createdAtBucket,
    required String payloadCiphertext,
    required String payloadNonce,
    String cipherSuite = MailPackageEnvelope.defaultCipherSuite,
  }) async {
    final unsigned = _codec.buildEnvelope(
      packageId: packageId,
      routingHint: routingHint,
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      payloadCiphertext: payloadCiphertext,
      payloadNonce: payloadNonce,
      senderSignature: '',
      cipherSuite: cipherSuite,
    );
    final canonicalHash = unsigned.integrity.canonicalHash;
    final signature = await signCanonicalHash(
      material: material,
      canonicalHash: canonicalHash,
    );
    return _codec.buildEnvelope(
      packageId: packageId,
      routingHint: routingHint,
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      payloadCiphertext: payloadCiphertext,
      payloadNonce: payloadNonce,
      senderSignature: signature,
      cipherSuite: cipherSuite,
    );
  }

  Future<String> signCanonicalHash({
    required IdentityKeyMaterial material,
    required String canonicalHash,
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
      final signature = await _signingAlgorithm.sign(
        utf8.encode(canonicalHash),
        keyPair: keyPair,
      );
      return _base64UrlNoPadding(signature.bytes);
    } finally {
      keyPair.destroy();
    }
  }

  Future<bool> verifyEnvelopeSignature({
    required MailPackageEnvelope envelope,
    required String senderIdentityPublicKey,
  }) async {
    try {
      if (envelope.integrity.signatureAlgorithm != 'ed25519') {
        return false;
      }
      final expectedHash = _codec.canonicalHash(envelope);
      if (expectedHash != envelope.integrity.canonicalHash) {
        return false;
      }
      return _signingAlgorithm.verify(
        utf8.encode(expectedHash),
        signature: Signature(
          _base64UrlDecode(envelope.integrity.senderSignature),
          publicKey: SimplePublicKey(
            _decodeKeyText(senderIdentityPublicKey, 'ed25519:'),
            type: KeyPairType.ed25519,
          ),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  String _hmacHint({
    required String secret,
    required String message,
  }) {
    final keyBytes = utf8.encode(secret);
    final digest =
        crypto.Hmac(crypto.sha256, keyBytes).convert(utf8.encode(message));
    return _base64UrlNoPadding(digest.bytes);
  }

  List<int> _decodeKeyText(String text, String prefix) {
    final encoded =
        text.startsWith(prefix) ? text.substring(prefix.length) : text;
    return _base64UrlDecode(encoded);
  }

  List<int> _base64UrlDecode(String input) {
    final normalized = input.replaceAll(RegExp(r'\s+'), '');
    final padded = normalized.padRight(
      normalized.length + (4 - normalized.length % 4) % 4,
      '=',
    );
    return base64Url.decode(padded);
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
