import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_security_service.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_test/flutter_test.dart';

String b64(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

Future<IdentityKeyMaterial> testMaterial() async {
  final pair = await Ed25519().newKeyPair();
  final privateBytes = await pair.extractPrivateKeyBytes();
  final publicKey = await pair.extractPublicKey();
  return IdentityKeyMaterial(
    record: IdentityKeyRecord(
      keyId: 'key_1',
      identityPublicKey: 'ed25519:${b64(publicKey.bytes)}',
      encryptionPublicKey: 'x25519:test',
      fingerprint: 'fingerprint',
      createdAt: 1770000000000,
    ),
    ed25519PrivateKey: b64(privateBytes),
    x25519PrivateKey: 'x25519-private',
  );
}

void main() {
  test('createdAtBucket floors to six hour bucket', () {
    final service = MailPackageSecurityService();
    const timestamp = 1770000000000;
    final bucket = service.createdAtBucket(timestamp);
    expect(bucket % const Duration(hours: 6).inMilliseconds, 0);
    expect(bucket <= timestamp, isTrue);
    expect(
      timestamp - bucket < const Duration(hours: 6).inMilliseconds,
      isTrue,
    );
  });

  test('routingHint and keyHint are stable and opaque', () {
    final service = MailPackageSecurityService();
    final first = service.routingHint(
      routingSecret: 'secret',
      conversationId: 'conversation-real-id',
      epochBucket: 1770000000000,
    );
    final second = service.routingHint(
      routingSecret: 'secret',
      conversationId: 'conversation-real-id',
      epochBucket: 1770000000000,
    );
    final rotated = service.routingHint(
      routingSecret: 'secret',
      conversationId: 'conversation-real-id',
      epochBucket: 1770021600000,
    );

    expect(first, second);
    expect(rotated, isNot(first));
    expect(first, isNot(contains('conversation-real-id')));
    expect(
      service.keyHint(conversationSecret: 'secret', keyVersion: 5),
      isNot(contains('5')),
    );
  });

  test('signs and verifies envelope signature', () async {
    final service = MailPackageSecurityService();
    final material = await testMaterial();
    final envelope = await service.signEnvelope(
      material: material,
      packageId: 'pkg_1',
      routingHint: 'routing',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'ciphertext',
      payloadNonce: 'nonce',
    );

    expect(envelope.integrity.senderSignature, isNotEmpty);
    expect(
      await service.verifyEnvelopeSignature(
        envelope: envelope,
        senderIdentityPublicKey: material.record.identityPublicKey,
      ),
      isTrue,
    );

    final tampered = envelope.copyWith(
      integrity: envelope.integrity,
    );
    final changedPayload = MailPackageSecurityService().signEnvelope(
      material: material,
      packageId: tampered.packageId,
      routingHint: tampered.routingHint,
      keyHint: tampered.keyHint,
      createdAtBucket: tampered.createdAtBucket,
      payloadCiphertext: 'changed',
      payloadNonce: tampered.payloadNonce,
    );
    final changed = await changedPayload;
    expect(
      await service.verifyEnvelopeSignature(
        envelope: changed.copyWith(integrity: envelope.integrity),
        senderIdentityPublicKey: material.record.identityPublicKey,
      ),
      isFalse,
    );
  });
}
