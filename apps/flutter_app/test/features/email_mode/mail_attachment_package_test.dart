import 'dart:convert';

import 'package:flutter_app/features/email_mode/data/mail_attachment_package_service.dart';
import 'package:flutter_app/features/email_mode/data/mail_inner_payload_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('manifest and chunks are generated with stable hashes', () {
    final service = const MailAttachmentPackageService(defaultChunkSize: 4);
    final bytes = utf8.encode('hello attachment');

    final package = service.buildPackage(
      conversationId: 'conv_1',
      attachmentId: 'att_1',
      fileName: 'a.txt',
      mimeType: 'text/plain',
      bytes: bytes,
      senderUserId: 'user_a',
      senderDeviceId: 'device_a',
      createdAt: 1,
    );

    expect(package.manifest.chunkCount, package.chunks.length);
    expect(package.manifest.fileSize, bytes.length);
    expect(package.manifest.chunkHashList, hasLength(package.chunks.length));
  });

  test('chunks can be reassembled', () {
    final service = const MailAttachmentPackageService(defaultChunkSize: 5);
    final bytes = utf8.encode('hello attachment');
    final package = service.buildPackage(
      conversationId: 'conv_1',
      attachmentId: 'att_1',
      fileName: 'a.txt',
      mimeType: 'text/plain',
      bytes: bytes,
      senderUserId: 'user_a',
      senderDeviceId: 'device_a',
      createdAt: 1,
    );

    final result = service.assemble(
      manifest: package.manifest,
      chunks: package.chunks.reversed.toList(),
    );

    expect(result.complete, isTrue);
    expect(result.bytes, bytes);
  });

  test('missing chunk is reported', () {
    final service = const MailAttachmentPackageService(defaultChunkSize: 4);
    final package = service.buildPackage(
      conversationId: 'conv_1',
      attachmentId: 'att_1',
      fileName: 'a.txt',
      mimeType: 'text/plain',
      bytes: utf8.encode('hello attachment'),
      senderUserId: 'user_a',
      senderDeviceId: 'device_a',
      createdAt: 1,
    );

    final result = service.assemble(
      manifest: package.manifest,
      chunks: package.chunks.skip(1).toList(),
    );

    expect(result.complete, isFalse);
    expect(result.missingIndexes, contains(0));
  });

  test('chunk hash mismatch is rejected', () {
    final service = const MailAttachmentPackageService(defaultChunkSize: 4);
    final package = service.buildPackage(
      conversationId: 'conv_1',
      attachmentId: 'att_1',
      fileName: 'a.txt',
      mimeType: 'text/plain',
      bytes: utf8.encode('hello attachment'),
      senderUserId: 'user_a',
      senderDeviceId: 'device_a',
      createdAt: 1,
    );
    final badChunk = package.chunks.first.toJson()
      ..['chunkCiphertext'] = base64UrlEncode(utf8.encode('bad'));
    final chunks = [
      MailAttachmentChunkInnerPayload.fromJson(
        Map<String, dynamic>.from(badChunk),
      ),
      ...package.chunks.skip(1),
    ];

    final result = service.assemble(
      manifest: package.manifest,
      chunks: chunks,
    );

    expect(result.complete, isFalse);
    expect(result.error, contains('Chunk hash mismatch'));
  });
}
