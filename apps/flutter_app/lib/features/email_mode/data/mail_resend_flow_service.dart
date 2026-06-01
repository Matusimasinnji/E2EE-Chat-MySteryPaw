import 'dart:math';

import 'email_outbox_repository.dart';
import 'mail_inner_payload_models.dart';

class MailMissingPackageResult {
  const MailMissingPackageResult({
    required this.missingSeq,
    required this.hashChainMismatch,
  });

  final List<int> missingSeq;
  final bool hashChainMismatch;

  bool get hasProblem => missingSeq.isNotEmpty || hashChainMismatch;
}

class MailResendFlowService {
  const MailResendFlowService({
    required EmailOutboxRepository outboxRepository,
    this.maxResendAttempts = 3,
  }) : _outboxRepository = outboxRepository;

  final EmailOutboxRepository _outboxRepository;
  final int maxResendAttempts;

  MailMissingPackageResult detectMissing({
    required int lastConfirmedSeq,
    required int incomingSeq,
    required String expectedPreviousEnvelopeHash,
    required String incomingPreviousEnvelopeHash,
  }) {
    final missing = <int>[];
    if (incomingSeq > lastConfirmedSeq + 1) {
      for (var seq = lastConfirmedSeq + 1; seq < incomingSeq; seq += 1) {
        missing.add(seq);
      }
    }
    return MailMissingPackageResult(
      missingSeq: missing,
      hashChainMismatch: expectedPreviousEnvelopeHash.isNotEmpty &&
          incomingPreviousEnvelopeHash != expectedPreviousEnvelopeHash,
    );
  }

  MailResendRequestInnerPayload buildResendRequest({
    required String conversationId,
    required List<int> missingSeq,
    required String requesterDeviceId,
    int? createdAt,
  }) {
    return const MailInnerPayloadBuilder().buildResendRequest(
      conversationId: conversationId,
      missingSeq: missingSeq,
      requesterDeviceId: requesterDeviceId,
      createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<int> rebuildTasksForRequest({
    required String userId,
    required MailResendRequestInnerPayload request,
  }) async {
    final tasks = await _outboxRepository.listTasks(userId);
    var created = 0;
    for (final seq in request.missingSeq) {
      final candidates = tasks.where((task) {
        if (task.conversationId != request.conversationId) return false;
        final marker = 'seq:$seq';
        return task.error?.contains(marker) == true ||
            task.plaintextPreviewLocalOnly?.contains(marker) == true;
      });
      for (final task in candidates.take(1)) {
        if (task.retryCount >= maxResendAttempts) continue;
        await _outboxRepository.saveTask(
          EmailOutboxTask(
            id: _newId('mail_resend'),
            userId: task.userId,
            targetType: task.targetType,
            targetId: task.targetId,
            toEmail: task.toEmail,
            fromAccountId: task.fromAccountId,
            packageId: task.packageId,
            mailBody: task.mailBody,
            status: EmailOutboxTaskStatus.ready,
            error: 'Resend task for seq:$seq',
            createdAt: DateTime.now().millisecondsSinceEpoch,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            isPlaceholderPackage: task.isPlaceholderPackage,
            innerPayloadType: task.innerPayloadType,
            conversationId: task.conversationId,
            plaintextPreviewLocalOnly: task.plaintextPreviewLocalOnly,
            keyVersion: task.keyVersion,
            cryptoModeOverride: task.cryptoMode,
            sendOrder: task.sendOrder,
            dependencyTaskIds: task.dependencyTaskIds,
            parentKeyPackageTaskId: task.parentKeyPackageTaskId,
            packageRole: task.packageRole,
            retryCount: task.retryCount + 1,
            maxRetryCount: task.maxRetryCount,
          ),
        );
        created += 1;
      }
    }
    return created;
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return '$prefix${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }
}
