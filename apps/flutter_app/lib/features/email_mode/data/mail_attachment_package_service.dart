import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'mail_inner_payload_models.dart';

class MailAttachmentPackage {
  const MailAttachmentPackage({
    required this.manifest,
    required this.chunks,
  });

  final MailAttachmentManifestInnerPayload manifest;
  final List<MailAttachmentChunkInnerPayload> chunks;
}

class MailAttachmentAssemblyResult {
  const MailAttachmentAssemblyResult({
    required this.complete,
    required this.missingIndexes,
    this.bytes,
    this.error,
  });

  final bool complete;
  final List<int> missingIndexes;
  final List<int>? bytes;
  final String? error;
}

class MailAttachmentPackageService {
  const MailAttachmentPackageService({
    this.defaultChunkSize = 256 * 1024,
    this.maxAttachmentBytes = 20 * 1024 * 1024,
  });

  final int defaultChunkSize;
  final int maxAttachmentBytes;

  MailAttachmentPackage buildPackage({
    required String conversationId,
    required String attachmentId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
    required String senderUserId,
    required String senderDeviceId,
    int? createdAt,
    int? chunkSize,
  }) {
    if (bytes.length > maxAttachmentBytes) {
      throw const FormatException('Attachment is larger than allowed.');
    }
    final size = chunkSize ?? defaultChunkSize;
    if (size <= 0) throw const FormatException('Chunk size is invalid.');
    final now = createdAt ?? DateTime.now().millisecondsSinceEpoch;
    final chunks = <MailAttachmentChunkInnerPayload>[];
    final chunkHashes = <String>[];
    final count = max(1, (bytes.length / size).ceil());
    for (var index = 0; index < count; index += 1) {
      final start = index * size;
      final end = min(bytes.length, start + size);
      final chunkBytes = bytes.sublist(start, end);
      final chunkHash = _sha256Hex(chunkBytes);
      chunkHashes.add(chunkHash);
      chunks.add(MailAttachmentChunkInnerPayload(
        conversationId: conversationId,
        attachmentId: attachmentId,
        chunkIndex: index,
        chunkCount: count,
        chunkHash: chunkHash,
        chunkCiphertext: base64UrlEncode(chunkBytes).replaceAll('=', ''),
        senderDeviceId: senderDeviceId,
        createdAt: now,
      ));
    }
    return MailAttachmentPackage(
      manifest: MailAttachmentManifestInnerPayload(
        conversationId: conversationId,
        attachmentId: attachmentId,
        fileName: fileName,
        mimeType: mimeType,
        fileSize: bytes.length,
        chunkSize: size,
        chunkCount: count,
        chunkHashList: chunkHashes,
        fileHash: _sha256Hex(bytes),
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        createdAt: now,
      ),
      chunks: chunks,
    );
  }

  MailAttachmentAssemblyResult assemble({
    required MailAttachmentManifestInnerPayload manifest,
    required List<MailAttachmentChunkInnerPayload> chunks,
  }) {
    final byIndex = {
      for (final chunk in chunks)
        if (chunk.attachmentId == manifest.attachmentId)
          chunk.chunkIndex: chunk,
    };
    final missing = <int>[];
    final bytes = <int>[];
    for (var index = 0; index < manifest.chunkCount; index += 1) {
      final chunk = byIndex[index];
      if (chunk == null) {
        missing.add(index);
        continue;
      }
      final chunkBytes = base64Url.decode(base64Url.normalize(
        chunk.chunkCiphertext,
      ));
      if (_sha256Hex(chunkBytes) != manifest.chunkHashList[index]) {
        return MailAttachmentAssemblyResult(
          complete: false,
          missingIndexes: missing,
          error: 'Chunk hash mismatch at $index.',
        );
      }
      bytes.addAll(chunkBytes);
    }
    if (missing.isNotEmpty) {
      return MailAttachmentAssemblyResult(
        complete: false,
        missingIndexes: missing,
      );
    }
    if (_sha256Hex(bytes) != manifest.fileHash ||
        bytes.length != manifest.fileSize) {
      return const MailAttachmentAssemblyResult(
        complete: false,
        missingIndexes: [],
        error: 'Attachment file hash mismatch.',
      );
    }
    return MailAttachmentAssemblyResult(
      complete: true,
      missingIndexes: const [],
      bytes: bytes,
    );
  }

  String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();
}
