import 'dart:convert';

import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import 'mail_inner_payload_models.dart';
import 'mail_package_import_store.dart';

class MailRevokeApplyResult {
  const MailRevokeApplyResult({
    required this.applied,
    required this.pending,
    required this.message,
  });

  final bool applied;
  final bool pending;
  final String message;
}

class MailRevokeFlowService {
  const MailRevokeFlowService({
    required ConversationCacheRepository cache,
    required MailPackageImportStore importStore,
  })  : _cache = cache,
        _importStore = importStore;

  final ConversationCacheRepository _cache;
  final MailPackageImportStore _importStore;

  MailRevokeInnerPayload buildRevoke({
    required String conversationId,
    required int targetSeq,
    String reasonCode = 'sender_recalled',
    int? createdAt,
  }) {
    return MailRevokeInnerPayload(
      conversationId: conversationId,
      targetSeq: targetSeq,
      reasonCode: reasonCode,
      createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<MailRevokeApplyResult> applyRevoke({
    required String userId,
    required String packageId,
    required String canonicalHash,
    required MailRevokeInnerPayload payload,
    required String revokerUserId,
  }) async {
    final existing = await _importStore.readRecord(userId, packageId);
    if (existing?.status == MailPackageImportStatus.appliedToConversation) {
      return const MailRevokeApplyResult(
        applied: false,
        pending: false,
        message: 'Revoke was already applied.',
      );
    }
    final messages = await _cache.readMessages(userId, payload.conversationId);
    var applied = false;
    final updated = <CiphertextMessage>[];
    for (final message in messages) {
      if (_matchesTarget(message, payload) &&
          message.senderUserId == revokerUserId) {
        updated.add(_recalled(message));
        applied = true;
      } else {
        updated.add(message);
      }
    }
    if (applied) {
      await _cache.writeMessages(userId, payload.conversationId, updated);
      await _cache.writePlaintext(
        userId,
        payload.conversationId,
        'mail_revoke_$packageId',
        '该消息已撤回',
      );
    }
    await _importStore.writeRecord(
      userId,
      MailPackageImportRecord(
        packageId: packageId,
        canonicalHash: canonicalHash,
        importedAt: DateTime.now().millisecondsSinceEpoch,
        status: applied
            ? MailPackageImportStatus.appliedToConversation
            : MailPackageImportStatus.pendingVerification,
        conversationId: payload.conversationId,
        messageSeq: payload.targetSeq,
        note: applied ? 'Revoke applied.' : 'Pending revoke target.',
      ),
    );
    return MailRevokeApplyResult(
      applied: applied,
      pending: !applied,
      message: applied ? 'Message recalled.' : 'Revoke target not found.',
    );
  }

  bool _matchesTarget(
      CiphertextMessage message, MailRevokeInnerPayload payload) {
    try {
      final header = jsonDecode(message.headerJson);
      if (header is Map<String, dynamic>) {
        final seq = int.tryParse(header['messageSeq']?.toString() ?? '');
        if (seq == payload.targetSeq) return true;
      }
    } catch (_) {
      // Ignore malformed legacy header JSON.
    }
    return false;
  }

  CiphertextMessage _recalled(CiphertextMessage message) {
    final header = _header(message);
    header['mailRecalled'] = true;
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
      deletedAt: DateTime.now(),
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
