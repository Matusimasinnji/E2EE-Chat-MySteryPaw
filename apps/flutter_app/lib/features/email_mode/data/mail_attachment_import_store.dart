import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../attachments/data/attachment_dtos.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import 'mail_attachment_package_service.dart';
import 'mail_import_apply_service.dart';
import 'mail_inner_payload_models.dart';

class MailAttachmentImportProgress {
  const MailAttachmentImportProgress({
    required this.attachmentId,
    required this.chunkCount,
    required this.receivedCount,
    required this.missingIndexes,
    required this.complete,
    this.conversationId,
    this.messageId,
    this.error,
  });

  final String attachmentId;
  final int chunkCount;
  final int receivedCount;
  final List<int> missingIndexes;
  final bool complete;
  final String? conversationId;
  final String? messageId;
  final String? error;
}

class MailAttachmentImportStore {
  MailAttachmentImportStore({
    FlutterSecureStorage? storage,
    required ConversationCacheRepository cache,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _cache = cache;

  final FlutterSecureStorage _storage;
  final ConversationCacheRepository _cache;

  String _manifestKey(String userId, String attachmentId) =>
      'emailMode.$userId.attachmentManifest.$attachmentId';
  String _chunkKey(String userId, String attachmentId, int index) =>
      'emailMode.$userId.attachmentChunk.$attachmentId.$index';
  String _failedChunkKey(String userId, String attachmentId, int index) =>
      'emailMode.$userId.attachmentChunkFailed.$attachmentId.$index';

  Future<MailAttachmentImportProgress> saveManifest({
    required String userId,
    required MailAttachmentManifestInnerPayload manifest,
  }) async {
    await _storage.write(
      key: _manifestKey(userId, manifest.attachmentId),
      value: jsonEncode(manifest.toJson()),
    );
    return progress(userId: userId, attachmentId: manifest.attachmentId);
  }

  Future<MailAttachmentImportProgress> saveChunk({
    required String userId,
    required MailAttachmentChunkInnerPayload chunk,
  }) async {
    final existing = await _storage.read(
      key: _chunkKey(userId, chunk.attachmentId, chunk.chunkIndex),
    );
    if (existing != null && existing.isNotEmpty) {
      return progress(userId: userId, attachmentId: chunk.attachmentId);
    }
    final manifest = await _readManifest(userId, chunk.attachmentId);
    if (manifest != null) {
      final expected = manifest.chunkHashList.length > chunk.chunkIndex &&
              chunk.chunkIndex >= 0
          ? manifest.chunkHashList[chunk.chunkIndex]
          : '';
      if (expected.isEmpty || expected != chunk.chunkHash) {
        await _storage.write(
          key: _failedChunkKey(userId, chunk.attachmentId, chunk.chunkIndex),
          value: jsonEncode({
            'chunkIndex': chunk.chunkIndex,
            'chunkHash': chunk.chunkHash,
            'expectedHash': expected,
            'failedAt': DateTime.now().millisecondsSinceEpoch,
          }),
        );
        return MailAttachmentImportProgress(
          attachmentId: chunk.attachmentId,
          chunkCount: manifest.chunkCount,
          receivedCount: (await _readChunks(userId, manifest)).length,
          missingIndexes: const [],
          complete: false,
          conversationId: manifest.conversationId,
          error: 'Attachment chunk hash mismatch.',
        );
      }
    }
    await _storage.write(
      key: _chunkKey(userId, chunk.attachmentId, chunk.chunkIndex),
      value: jsonEncode(chunk.toJson()),
    );
    return progress(userId: userId, attachmentId: chunk.attachmentId);
  }

  Future<MailAttachmentImportProgress> progress({
    required String userId,
    required String attachmentId,
  }) async {
    final manifest = await _readManifest(userId, attachmentId);
    if (manifest == null) {
      return MailAttachmentImportProgress(
        attachmentId: attachmentId,
        chunkCount: 0,
        receivedCount: 0,
        missingIndexes: const [],
        complete: false,
        error: '缺少附件 manifest。',
      );
    }
    final chunks = await _readChunks(userId, manifest);
    final missing = [
      for (var i = 0; i < manifest.chunkCount; i += 1)
        if (!chunks.any((chunk) => chunk.chunkIndex == i)) i,
    ];
    return MailAttachmentImportProgress(
      attachmentId: attachmentId,
      chunkCount: manifest.chunkCount,
      receivedCount: chunks.length,
      missingIndexes: missing,
      complete: missing.isEmpty,
      conversationId: manifest.conversationId,
    );
  }

  Future<MailAttachmentImportProgress> assembleAndWriteToChat({
    required String userId,
    required String attachmentId,
    required String packageId,
    required String senderUserId,
    required String senderDeviceId,
    bool localDevOnly = true,
  }) async {
    final manifest = await _readManifest(userId, attachmentId);
    if (manifest == null) {
      return MailAttachmentImportProgress(
        attachmentId: attachmentId,
        chunkCount: 0,
        receivedCount: 0,
        missingIndexes: const [],
        complete: false,
        error: '缺少附件 manifest。',
      );
    }
    final chunks = await _readChunks(userId, manifest);
    final assembled = const MailAttachmentPackageService().assemble(
      manifest: manifest,
      chunks: chunks,
    );
    if (!assembled.complete || assembled.bytes == null) {
      return MailAttachmentImportProgress(
        attachmentId: attachmentId,
        chunkCount: manifest.chunkCount,
        receivedCount: chunks.length,
        missingIndexes: assembled.missingIndexes,
        complete: false,
        conversationId: manifest.conversationId,
        error: assembled.error,
      );
    }
    await _cache.writeAttachmentBytes(userId, attachmentId, assembled.bytes!);
    final messageId = 'email_attachment_${_sanitizeId(attachmentId)}';
    final existing = await _cache.readMessages(userId, manifest.conversationId);
    if (!existing.any((message) => message.id == messageId)) {
      final attachmentPayload = AttachmentMessagePayload(
        type: AttachmentKind.file,
        attachmentId: attachmentId,
        fileKey: 'local-dev-only',
        fileNonce: 'local-dev-only',
        ciphertextSha256: sha256.convert(assembled.bytes!).toString(),
        originalSize: manifest.fileSize,
        paddedSize: manifest.fileSize,
        mimeType: manifest.mimeType,
        fileName: manifest.fileName,
      );
      final header = {
        'kind': 'email-import-attachment',
        'source': 'email_import',
        'packageId': packageId,
        'attachmentId': attachmentId,
        'cryptoMode': localDevOnly ? 'localDevOnly' : 'e2ee',
      };
      final message = CiphertextMessage(
        id: messageId,
        conversationId: manifest.conversationId,
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        ciphertext: MailImportApplyService.localDevCipherPrefix +
            base64UrlEncode(utf8.encode(attachmentPayload.encodeForMessage())),
        nonce: '',
        headerJson: jsonEncode(header),
        createdAt: DateTime.fromMillisecondsSinceEpoch(manifest.createdAt),
      );
      await _cache.writeMessages(
        userId,
        manifest.conversationId,
        [...existing, message],
      );
      await _cache.writePlaintext(
        userId,
        manifest.conversationId,
        messageId,
        attachmentPayload.encodeForMessage(),
      );
    }
    return MailAttachmentImportProgress(
      attachmentId: attachmentId,
      chunkCount: manifest.chunkCount,
      receivedCount: chunks.length,
      missingIndexes: const [],
      complete: true,
      conversationId: manifest.conversationId,
      messageId: messageId,
    );
  }

  Future<MailAttachmentManifestInnerPayload?> _readManifest(
    String userId,
    String attachmentId,
  ) async {
    final raw = await _storage.read(key: _manifestKey(userId, attachmentId));
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    return MailAttachmentManifestInnerPayload.fromJson(decoded);
  }

  Future<List<MailAttachmentChunkInnerPayload>> _readChunks(
    String userId,
    MailAttachmentManifestInnerPayload manifest,
  ) async {
    final chunks = <MailAttachmentChunkInnerPayload>[];
    for (var i = 0; i < manifest.chunkCount; i += 1) {
      final raw = await _storage.read(
        key: _chunkKey(userId, manifest.attachmentId, i),
      );
      if (raw == null || raw.isEmpty) continue;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        chunks.add(MailAttachmentChunkInnerPayload.fromJson(decoded));
      }
    }
    return chunks;
  }

  String _sanitizeId(String value) {
    return value.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
  }

  Future<int> clearCompletedAttachmentCache(String userId) async {
    final all = await _storage.readAll();
    final manifestPrefix = 'emailMode.$userId.attachmentManifest.';
    var removed = 0;
    for (final entry in all.entries) {
      if (!entry.key.startsWith(manifestPrefix)) continue;
      final decoded = jsonDecode(entry.value);
      if (decoded is! Map<String, dynamic>) continue;
      final manifest = MailAttachmentManifestInnerPayload.fromJson(decoded);
      final progress = await this
          .progress(userId: userId, attachmentId: manifest.attachmentId);
      if (!progress.complete) continue;
      await _deleteAttachmentCache(userId, manifest.attachmentId);
      removed += 1;
    }
    return removed;
  }

  Future<int> clearExpiredFailedChunks(
    String userId, {
    Duration olderThan = const Duration(days: 7),
  }) async {
    final all = await _storage.readAll();
    final prefix = 'emailMode.$userId.attachmentChunkFailed.';
    final now = DateTime.now().millisecondsSinceEpoch;
    var removed = 0;
    for (final entry in all.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final decoded = jsonDecode(entry.value);
      final failedAt = decoded is Map<String, dynamic>
          ? int.tryParse(decoded['failedAt']?.toString() ?? '') ?? 0
          : 0;
      if (failedAt > 0 && now - failedAt < olderThan.inMilliseconds) continue;
      await _storage.delete(key: entry.key);
      removed += 1;
    }
    return removed;
  }

  Future<void> _deleteAttachmentCache(
      String userId, String attachmentId) async {
    await _storage.delete(key: _manifestKey(userId, attachmentId));
    final all = await _storage.readAll();
    final chunkPrefix = 'emailMode.$userId.attachmentChunk.$attachmentId.';
    for (final key in all.keys.where((key) => key.startsWith(chunkPrefix))) {
      await _storage.delete(key: key);
    }
  }
}
