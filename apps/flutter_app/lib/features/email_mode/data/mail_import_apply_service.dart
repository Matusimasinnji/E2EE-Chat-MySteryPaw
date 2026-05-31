import 'dart:convert';

import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import 'mail_inner_payload_models.dart';
import 'mail_package_import_store.dart';
import 'mail_receipt_flow_service.dart';
import 'mail_revoke_flow_service.dart';

class MailImportApplyResult {
  const MailImportApplyResult({
    required this.status,
    this.conversationId,
    this.messageId,
    this.message,
  });

  final MailPackageImportStatus status;
  final String? conversationId;
  final String? messageId;
  final String? message;

  bool get applied => status == MailPackageImportStatus.appliedToConversation;
}

class MailImportApplyService {
  const MailImportApplyService({
    required ConversationCacheRepository cache,
    required MailPackageImportStore importStore,
  })  : _cache = cache,
        _importStore = importStore;

  final ConversationCacheRepository _cache;
  final MailPackageImportStore _importStore;

  static const localDevCipherPrefix = 'email-import-local-dev-v1:';

  Future<MailImportApplyResult> applyMessagePayloadToConversation({
    required String userId,
    required String packageId,
    required String canonicalHash,
    required MailMessageInnerPayload payload,
    required bool localDevOnly,
  }) async {
    final innerMessageId = payload.messageId.trim();
    if (innerMessageId.isEmpty) {
      return _markApplyFailed(
        userId: userId,
        packageId: packageId,
        message: 'Inner messageId is missing.',
      );
    }

    final currentRecord = await _importStore.readRecord(userId, packageId);
    if (currentRecord?.status ==
        MailPackageImportStatus.appliedToConversation) {
      return MailImportApplyResult(
        status: MailPackageImportStatus.duplicatePackage,
        conversationId: currentRecord?.appliedConversationId,
        messageId: currentRecord?.appliedMessageId,
        message: 'This mail package has already been written to chat.',
      );
    }

    final records = await _importStore.readRecords(userId);
    for (final record in records) {
      if (record.packageId == packageId) continue;
      if (record.status == MailPackageImportStatus.appliedToConversation &&
          record.innerMessageId == innerMessageId) {
        return MailImportApplyResult(
          status: MailPackageImportStatus.duplicateInnerPackage,
          conversationId: record.appliedConversationId,
          messageId: record.appliedMessageId,
          message: 'This inner message has already been written to chat.',
        );
      }
    }

    final conversations = await _cache.readConversations(userId);
    ConversationSummary? conversation;
    for (final item in conversations) {
      if (item.id == payload.conversationId) {
        conversation = item;
        break;
      }
    }
    if (conversation == null) {
      await _upsertRecord(
        userId,
        _baseRecord(
          existing: currentRecord,
          packageId: packageId,
          canonicalHash: canonicalHash,
          payload: payload,
          status: MailPackageImportStatus.conversationNotFound,
          note: 'Unable to match local conversation.',
        ),
      );
      return const MailImportApplyResult(
        status: MailPackageImportStatus.conversationNotFound,
        message: 'Unable to match local conversation.',
      );
    }

    final messageId = 'email_${_sanitizeId(innerMessageId)}';
    final existingMessages = await _cache.readMessages(
      userId,
      payload.conversationId,
    );
    if (existingMessages.any((message) => message.id == messageId)) {
      await _markApplied(
        userId: userId,
        existing: currentRecord,
        packageId: packageId,
        canonicalHash: canonicalHash,
        payload: payload,
        appliedMessageId: messageId,
        note: 'Message was already present in local cache.',
      );
      return MailImportApplyResult(
        status: MailPackageImportStatus.appliedToConversation,
        conversationId: payload.conversationId,
        messageId: messageId,
        message: 'Message was already present in local cache.',
      );
    }

    final header = <String, Object?>{
      'kind': 'email-import',
      'source': 'email_import',
      'packageId': packageId,
      'innerMessageId': innerMessageId,
      'importedAt': DateTime.now().millisecondsSinceEpoch,
      'cryptoMode': localDevOnly ? 'localDevOnly' : 'e2ee',
      'conversationId': payload.conversationId,
      'senderUserId': payload.senderUserId,
      'senderDeviceId': payload.senderDeviceId,
      'messageSeq': payload.messageSeq,
      'previousEnvelopeHash': payload.previousEnvelopeHash,
    };
    final message = CiphertextMessage(
      id: messageId,
      conversationId: payload.conversationId,
      senderUserId: payload.senderUserId,
      senderDeviceId: payload.senderDeviceId,
      ciphertext: _encodeLocalDevPlaintext(payload.plaintextBody),
      nonce: '',
      headerJson: jsonEncode(header),
      keyVersion: payload.keyVersion,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        payload.createdAt > 0
            ? payload.createdAt
            : DateTime.now().millisecondsSinceEpoch,
      ),
    );

    await _cache.writeMessages(
      userId,
      payload.conversationId,
      [...existingMessages, message],
    );
    await _cache.writePlaintext(
      userId,
      payload.conversationId,
      messageId,
      _displayText(payload.plaintextBody, localDevOnly: localDevOnly),
    );
    await _markApplied(
      userId: userId,
      existing: currentRecord,
      packageId: packageId,
      canonicalHash: canonicalHash,
      payload: payload,
      appliedMessageId: messageId,
      note: 'Written to local conversation cache.',
    );

    return MailImportApplyResult(
      status: MailPackageImportStatus.appliedToConversation,
      conversationId: payload.conversationId,
      messageId: messageId,
      message: 'Written to chat.',
    );
  }

  Future<bool> applyReceiptPayload({
    required String userId,
    required String packageId,
    required String canonicalHash,
    required MailReceiptInnerPayload payload,
  }) {
    return MailReceiptFlowService(
      cache: _cache,
      importStore: _importStore,
    ).applyReceipt(
      userId: userId,
      packageId: packageId,
      canonicalHash: canonicalHash,
      payload: payload,
    );
  }

  Future<MailRevokeApplyResult> applyRevokePayload({
    required String userId,
    required String packageId,
    required String canonicalHash,
    required MailRevokeInnerPayload payload,
    required String revokerUserId,
  }) {
    return MailRevokeFlowService(
      cache: _cache,
      importStore: _importStore,
    ).applyRevoke(
      userId: userId,
      packageId: packageId,
      canonicalHash: canonicalHash,
      payload: payload,
      revokerUserId: revokerUserId,
    );
  }

  Future<MailImportApplyResult> _markApplyFailed({
    required String userId,
    required String packageId,
    required String message,
  }) async {
    final existing = await _importStore.readRecord(userId, packageId);
    if (existing != null) {
      await _importStore.writeRecord(
        userId,
        existing.copyWith(
          status: MailPackageImportStatus.applyFailed,
          note: message,
        ),
      );
    }
    return MailImportApplyResult(
      status: MailPackageImportStatus.applyFailed,
      message: message,
    );
  }

  Future<void> _markApplied({
    required String userId,
    required MailPackageImportRecord? existing,
    required String packageId,
    required String canonicalHash,
    required MailMessageInnerPayload payload,
    required String appliedMessageId,
    required String note,
  }) async {
    await _upsertRecord(
      userId,
      _baseRecord(
        existing: existing,
        packageId: packageId,
        canonicalHash: canonicalHash,
        payload: payload,
        status: MailPackageImportStatus.appliedToConversation,
        note: note,
      ).copyWith(
        appliedConversationId: payload.conversationId,
        appliedMessageId: appliedMessageId,
        appliedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  MailPackageImportRecord _baseRecord({
    required MailPackageImportRecord? existing,
    required String packageId,
    required String canonicalHash,
    required MailMessageInnerPayload payload,
    required MailPackageImportStatus status,
    required String note,
  }) {
    return (existing ??
            MailPackageImportRecord(
              packageId: packageId,
              canonicalHash: canonicalHash,
              importedAt: DateTime.now().millisecondsSinceEpoch,
              status: status,
              innerPackageId: payload.antiReplay['innerPackageId']?.toString(),
              innerMessageId: payload.messageId,
              conversationId: payload.conversationId,
              senderDeviceId: payload.senderDeviceId,
              messageSeq: payload.messageSeq,
              previousEnvelopeHash: payload.previousEnvelopeHash,
            ))
        .copyWith(
      status: status,
      innerMessageId: payload.messageId,
      note: note,
    );
  }

  Future<void> _upsertRecord(
    String userId,
    MailPackageImportRecord record,
  ) {
    return _importStore.writeRecord(userId, record);
  }

  static String _encodeLocalDevPlaintext(String text) {
    return '$localDevCipherPrefix${base64UrlEncode(utf8.encode(text))}';
  }

  static String decodeLocalDevPlaintext(String ciphertext) {
    if (!ciphertext.startsWith(localDevCipherPrefix)) {
      throw const FormatException('Invalid email import ciphertext.');
    }
    final encoded = ciphertext.substring(localDevCipherPrefix.length);
    return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
  }

  static String _displayText(String text, {required bool localDevOnly}) {
    if (!localDevOnly) return text;
    return '邮箱导入 / 本地开发密钥\n$text';
  }

  static String _sanitizeId(String value) {
    return value.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
  }
}
