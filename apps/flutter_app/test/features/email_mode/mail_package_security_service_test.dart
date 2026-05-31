import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_security_service.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_models.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_test/flutter_test.dart';

String _b64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

Future<IdentityKeyMaterial> _testMaterial() async {
  final pair = await Ed25519().newKeyPair();
  final privateBytes = await pair.extractPrivateKeyBytes();
  final publicKey = await pair.extractPublicKey();
  return IdentityKeyMaterial(
    record: IdentityKeyRecord(
      keyId: 'key_1',
      identityPublicKey: 'ed25519:${_b64(publicKey.bytes)}',
      encryptionPublicKey: 'x25519:test',
      fingerprint: 'fingerprint',
      createdAt: 1770000000000,
    ),
    ed25519PrivateKey: _b64(privateBytes),
    x25519PrivateKey: 'x25519-private',
  );
}

void main() {
  test('signEnvelope then verifyEnvelopeSignature succeeds', () async {
    final service = MailPackageSecurityService();
    final material = await _testMaterial();
    final envelope = await service.signEnvelope(
      material: material,
      packageId: 'pkg_1',
      routingHint: 'routing',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'ciphertext',
      payloadNonce: 'nonce',
    );

    expect(
      await service.verifyEnvelopeSignature(
        envelope: envelope,
        senderIdentityPublicKey: material.record.identityPublicKey,
      ),
      isTrue,
    );
  });

  test('payload tampering fails verification', () async {
    final service = MailPackageSecurityService();
    final material = await _testMaterial();
    final envelope = await service.signEnvelope(
      material: material,
      packageId: 'pkg_1',
      routingHint: 'routing',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'ciphertext',
      payloadNonce: 'nonce',
    );

    expect(
      await service.verifyEnvelopeSignature(
        envelope: envelope.copyWith(payloadCiphertext: 'changed'),
        senderIdentityPublicKey: material.record.identityPublicKey,
      ),
      isFalse,
    );
  });

  test('signature tampering fails verification', () async {
    final service = MailPackageSecurityService();
    final material = await _testMaterial();
    final envelope = await service.signEnvelope(
      material: material,
      packageId: 'pkg_1',
      routingHint: 'routing',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'ciphertext',
      payloadNonce: 'nonce',
    );
    final changed = envelope.copyWith(
      integrity: envelope.integrity.copyWithForTest(
        senderSignature: _b64(List<int>.filled(64, 0)),
      ),
    );

    expect(
      await service.verifyEnvelopeSignature(
        envelope: changed,
        senderIdentityPublicKey: material.record.identityPublicKey,
      ),
      isFalse,
    );
  });
}

extension on MailPackageIntegrity {
  MailPackageIntegrity copyWithForTest({String? senderSignature}) {
    return MailPackageIntegrity(
      canonicalHash: canonicalHash,
      signatureAlgorithm: signatureAlgorithm,
      senderSignature: senderSignature ?? this.senderSignature,
    );
  }
}
