import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_app/features/attachments/data/attachment_crypto.dart';
import 'package:flutter_app/features/attachments/data/attachment_dtos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('calculatePaddedSize uses configured buckets', () {
    expect(calculatePaddedSize(18 * 1024), 32 * 1024);
    expect(calculatePaddedSize(380 * 1024), 384 * 1024);
    expect(calculatePaddedSize((5.2 * 1024 * 1024).round()), 6 * 1024 * 1024);
    expect(calculatePaddedSize((21.3 * 1024 * 1024).round()), 22 * 1024 * 1024);
    expect(calculatePaddedSize(100 * 1024 * 1024), 100 * 1024 * 1024);
    expect(
      () => calculatePaddedSize(100 * 1024 * 1024 + 1),
      throwsStateError,
    );
  });

  test(
      'encryptAttachment ciphertext does not expose plaintext and decrypts back',
      () async {
    final bytes = Uint8List.fromList(utf8.encode('plain secret attachment'));
    final encrypted = await encryptAttachment(bytes);

    expect(
      utf8.decode(encrypted.ciphertext, allowMalformed: true),
      isNot(contains('plain secret attachment')),
    );

    final decrypted = await decryptAttachment(
      EncryptedAttachmentPayload(
        ciphertext: encrypted.ciphertext,
        fileKey: encrypted.fileKey,
        fileNonce: encrypted.fileNonce,
        ciphertextSha256: encrypted.ciphertextSha256,
        originalSize: encrypted.originalSize,
      ),
    );
    expect(decrypted, bytes);
  });

  test('removePadding trims to original size', () {
    final padded = Uint8List.fromList([1, 2, 3, 99, 99]);
    expect(removePadding(padded, 3), Uint8List.fromList([1, 2, 3]));
  });

  test('attachment metadata json encodes and decodes supported kinds', () {
    for (final kind in AttachmentKind.values) {
      final payload = AttachmentMessagePayload(
        type: kind,
        attachmentId: 'att_1',
        fileKey: 'key',
        fileNonce: 'nonce',
        ciphertextSha256: 'a' * 64,
        originalSize: 123,
        paddedSize: 65536,
        mimeType: kind == AttachmentKind.file ? 'application/pdf' : 'image/png',
        fileName: kind == AttachmentKind.file ? 'document.pdf' : null,
        width: kind == AttachmentKind.file ? null : 256,
        height: kind == AttachmentKind.file ? null : 256,
      );

      final decoded =
          AttachmentMessagePayload.tryDecode(payload.encodeForMessage());
      expect(decoded, isNotNull);
      expect(decoded!.type, kind);
      expect(decoded.attachmentId, 'att_1');
    }
  });
}
