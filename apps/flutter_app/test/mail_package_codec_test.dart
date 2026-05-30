import 'dart:convert';

import 'package:flutter_app/features/email_mode/data/mail_package_codec.dart';
import 'package:flutter_app/features/email_mode/data/mail_package_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late MailPackageCodec codec;
  late MailPackageEnvelope envelope;

  setUp(() {
    codec = MailPackageCodec();
    envelope = codec.buildEnvelope(
      packageId: 'pkg_001',
      routingHint: 'route_opaque',
      keyHint: 'key_opaque',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'ciphertext',
      payloadNonce: 'nonce',
      senderSignature: 'signature',
    );
  });

  test('encode/decode roundtrip and BEGIN/END parsing', () {
    final body = codec.buildMailBody(envelope);
    expect(body, contains(MailPackageCodec.beginMarker));
    expect(body, contains(MailPackageCodec.endMarker));
    expect(body.contains(MailPackageCodec.subject), isFalse);

    final parsed = codec.parseMailBody(body);
    expect(parsed.packageId, envelope.packageId);
    expect(parsed.integrity.canonicalHash, envelope.integrity.canonicalHash);
  });

  test('invalid text throws and base64url padding is accepted', () {
    expect(
      () => codec.parseMailBody('not a package'),
      throwsA(isA<FormatException>()),
    );

    final encoded = codec.encodeEnvelope(envelope);
    final parsed = codec.decodeEnvelope('$encoded==');
    expect(parsed.packageId, envelope.packageId);
  });

  test('canonical JSON is stable and ignores senderSignature', () {
    final first = codec.canonicalJson({
      'b': 2,
      'a': 1,
      'integrity': {
        'senderSignature': 'one',
        'canonicalHash': 'sha256:x',
      },
      'n': null,
    });
    final second = codec.canonicalJson({
      'integrity': {
        'canonicalHash': 'sha256:x',
        'senderSignature': 'two',
      },
      'a': 1,
      'b': 2,
    });
    expect(first, second);
    expect(first, isNot(contains('senderSignature')));
    expect(first, isNot(contains('"n"')));
  });

  test('envelope validation catches hash, signature, and duplicates', () {
    codec.validateEnvelope(
      envelope,
      verifySignature: ({
        required canonicalHash,
        required signature,
        required signatureAlgorithm,
      }) =>
          signature == 'signature' && signatureAlgorithm == 'ed25519',
    );

    expect(
      () => codec.validateEnvelope(
        envelope.copyWith(
          integrity: const MailPackageIntegrity(
            canonicalHash: 'sha256:wrong',
            signatureAlgorithm: 'ed25519',
            senderSignature: 'signature',
          ),
        ),
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => codec.validateEnvelope(
        envelope,
        verifySignature: ({
          required canonicalHash,
          required signature,
          required signatureAlgorithm,
        }) =>
            false,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => codec.validateEnvelope(
        envelope,
        importedPackageIds: {'pkg_001'},
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('envelope privacy boundary rejects sensitive outer fields', () {
    final json = envelope.toJson()..['messageSeq'] = 1;
    final encoded = base64UrlEncode(utf8.encode(jsonEncode(json)));
    expect(
        () => codec.decodeEnvelope(encoded), throwsA(isA<FormatException>()));

    final outer = envelope.toJson();
    for (final field in [
      'messageSeq',
      'conversationId',
      'senderDeviceId',
      'payloadKind',
      'attachmentName',
      'keyVersion',
    ]) {
      expect(jsonEncode(outer), isNot(contains(field)));
    }
  });

  test('inner payload types parse', () {
    for (final type in [
      'message',
      'receipt',
      'keyCrossCheck',
      'keyPackage',
      'resendRequest',
      'revoke',
    ]) {
      expect(
        MailInnerPayload.fromJson({'innerType': type}).type.name,
        type,
      );
    }
  });
}
