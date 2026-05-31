import 'dart:convert';

import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import 'mail_inner_payload_models.dart';
import 'mail_package_import_store.dart';

class MailReceiptFlowService {
  const MailReceiptFlowService({
    required ConversationCacheRepository cache,
    required MailPackageImportStore importStore,
  })  : _cache = cache,
        _importStore = importStore;

  final ConversationCacheRepository _cache;
  final MailPackageImportStore _importStore;

  MailReceiptInnerPayload buildReceiptForMessage({
    required MailMessageInnerPayload message,
    required String receivedEnvelopeHash,
    required String receiverUserId,
    required String receiverDeviceId,
    int? receivedAt,
  }) {
    return MailReceiptInnerPayload(
      conversationId: message.conversationId,
      receivedSeq: message.messageSeq,
      receivedEnvelopeHash: receivedEnvelopeHash,
      receiverUserId: receiverUserId,
      receiverDeviceId: receiverDeviceId,
      receivedAt: receivedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<bool> applyReceipt({
    required String userId,
    required String packageId,
    required String canonicalHash,
    required MailReceiptInnerPayload payload,
  }) async {
    final existing = await _importStore.readRecord(userId, packageId);
    if (existing?.status == MailPackageImportStatus.appliedToConversation) {
      return false;
    }
    final messages = await _cache.readMessages(userId, payload.conversationId);
    var changed = false;
    final updated = [
      for (final message in messages)
        if (_matchesReceipt(message, payload))
          _withReceiptStatus(message, payload).also((_) => changed = true)
        else
          message,
    ];
    if (changed) {
      await _cache.writeMessages(userId, payload.conversationId, updated);
      for (final message in updated) {
        if (!_matchesReceipt(message, payload)) continue;
        final plaintext = await _cache.readPlaintext(
          userId,
          payload.conversationId,
          message.id,
        );
        if (plaintext == null || plaintext.contains('对方已收到')) continue;
        await _cache.writePlaintext(
          userId,
          payload.conversationId,
          message.id,
          '$plaintext\n对方已收到',
        );
      }
    }
    await _importStore.writeRecord(
      userId,
      MailPackageImportRecord(
        packageId: packageId,
        canonicalHash: canonicalHash,
        importedAt: DateTime.now().millisecondsSinceEpoch,
        status: changed
            ? MailPackageImportStatus.appliedToConversation
            : MailPackageImportStatus.conversationNotFound,
        conversationId: payload.conversationId,
        messageSeq: payload.receivedSeq,
        envelopeHash: payload.receivedEnvelopeHash,
        note: changed ? 'Receipt applied.' : 'Receipt target not found.',
      ),
    );
    return changed;
  }

  bool _matchesReceipt(
      CiphertextMessage message, MailReceiptInnerPayload receipt) {
    if (message.conversationId != receipt.conversationId) return false;
    try {
      final header = jsonDecode(message.headerJson);
      if (header is Map<String, dynamic>) {
        if (header['packageId']?.toString() == receipt.receivedEnvelopeHash) {
          return true;
        }
        final seq = int.tryParse(header['messageSeq']?.toString() ?? '');
        if (seq == receipt.receivedSeq) return true;
      }
    } catch (_) {
      // Ignore malformed legacy header JSON.
    }
    return false;
  }

  CiphertextMessage _withReceiptStatus(
    CiphertextMessage message,
    MailReceiptInnerPayload receipt,
  ) {
    final header = _header(message);
    header['mailReceiptStatus'] = 'received';
    header['mailReceiptAt'] = receipt.receivedAt;
    return CiphertextMessage(
      id: message.id,
      conversationId: message.conversationId,
      senderUserId: message.senderUserId,
      senderDeviceId: message.senderDeviceId,
      ciphertext: message.ciphertext,
      nonce: message.nonce,
      headerJson: jsonEncode(header),
      createdAt: message.createdAt,
      keyVersion: message.keyVersion,
      deletedAt: message.deletedAt,
    );
  }

  Map<String, Object?> _header(CiphertextMessage message) {
    try {
      final decoded = jsonDecode(message.headerJson);
      if (decoded is Map<String, dynamic>) {
        return Map<String, Object?>.from(decoded);
      }
    } catch (_) {
      // Ignore malformed legacy header JSON.
    }
    return <String, Object?>{};
  }
}

extension _Also<T> on T {
  T also(void Function(T value) action) {
    action(this);
    return this;
  }
}
