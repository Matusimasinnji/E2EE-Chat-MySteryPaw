import 'package:flutter_app/features/email_mode/data/mail_package_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('buildMailBody and parseMailBody roundtrip', () {
    final codec = MailPackageCodec();
    final envelope = codec.buildEnvelope(
      packageId: 'pkg_1',
      routingHint: 'route',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'cipher',
      payloadNonce: 'nonce',
      senderSignature: 'signature',
    );

    final body = codec.buildMailBody(envelope);
    final parsed = codec.parseMailBody(body);

    expect(parsed.packageId, 'pkg_1');
    expect(parsed.integrity.canonicalHash, envelope.integrity.canonicalHash);
    expect(parsed.integrity.senderSignature, 'signature');
  });

  test('canonicalHash is stable for reordered JSON input', () {
    final codec = MailPackageCodec();
    final first = codec.canonicalJson({
      'b': 2,
      'a': 1,
      'integrity': {
        'senderSignature': 'one',
        'canonicalHash': 'sha256:one',
      },
    });
    final second = codec.canonicalJson({
      'integrity': {
        'canonicalHash': 'sha256:two',
        'senderSignature': 'two',
      },
      'a': 1,
      'b': 2,
    });

    expect(first, second);
    expect(first, isNot(contains('senderSignature')));
    expect(first, isNot(contains('canonicalHash')));
  });

  test('duplicate package is rejected', () {
    final codec = MailPackageCodec();
    final envelope = codec.buildEnvelope(
      packageId: 'pkg_1',
      routingHint: 'route',
      keyHint: 'key',
      createdAtBucket: 1770000000000,
      payloadCiphertext: 'cipher',
      payloadNonce: 'nonce',
      senderSignature: 'signature',
    );

    expect(
      () => codec.validateEnvelope(envelope, importedPackageIds: {'pkg_1'}),
      throwsA(isA<FormatException>()),
    );
  });
}
