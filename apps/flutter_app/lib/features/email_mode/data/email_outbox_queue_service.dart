import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'email_outbox_repository.dart';
import 'mail_smtp_send_service.dart';

class EmailOutboxQueueResult {
  const EmailOutboxQueueResult({
    required this.attempted,
    required this.sent,
    required this.failed,
    required this.skipped,
  });

  final int attempted;
  final int sent;
  final int failed;
  final int skipped;
}

class EmailOutboxQueueService {
  EmailOutboxQueueService({
    required EmailOutboxRepository outboxRepository,
    required MailSmtpSendService smtpService,
    FlutterSecureStorage? storage,
  })  : _outboxRepository = outboxRepository,
        _smtpService = smtpService,
        _storage = storage ?? const FlutterSecureStorage();

  final EmailOutboxRepository _outboxRepository;
  final MailSmtpSendService _smtpService;
  final FlutterSecureStorage _storage;

  String _pausedKey(String userId) => 'emailMode.$userId.outboxQueue.paused';

  Future<bool> isPaused(String userId) async {
    return await _storage.read(key: _pausedKey(userId)) == '1';
  }

  Future<void> pause(String userId) {
    return _storage.write(key: _pausedKey(userId), value: '1');
  }

  Future<void> resume(String userId) {
    return _storage.delete(key: _pausedKey(userId));
  }

  Future<EmailOutboxQueueResult> sendPending({
    required String userId,
    String? fromAccountId,
    String? targetId,
    int perAccountConcurrency = 1,
    bool allowLocalDevOnly = false,
  }) async {
    if (await isPaused(userId)) {
      return const EmailOutboxQueueResult(
        attempted: 0,
        sent: 0,
        failed: 0,
        skipped: 0,
      );
    }
    await _outboxRepository.repairStaleSending(userId);
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = (await _outboxRepository.listTasksInSendOrder(userId))
        .where((task) =>
            (task.status == EmailOutboxTaskStatus.ready ||
                task.status == EmailOutboxTaskStatus.copied ||
                task.status == EmailOutboxTaskStatus.failed) &&
            (fromAccountId == null || task.fromAccountId == fromAccountId) &&
            (targetId == null || task.targetId == targetId) &&
            (allowLocalDevOnly || !task.localDevOnly) &&
            task.retryCount < task.maxRetryCount &&
            (task.nextRetryAt == null || task.nextRetryAt! <= now))
        .toList();
    final activeByAccount = <String, int>{};
    var attempted = 0;
    var sent = 0;
    var failed = 0;
    var skipped = 0;
    for (final task in tasks) {
      if (!await _canSendTask(userId, task)) {
        skipped += 1;
        continue;
      }
      final active = activeByAccount[task.fromAccountId] ?? 0;
      if (active >= perAccountConcurrency) {
        skipped += 1;
        continue;
      }
      activeByAccount[task.fromAccountId] = active + 1;
      attempted += 1;
      try {
        await _smtpService.sendTask(userId: userId, taskId: task.id);
        sent += 1;
      } catch (_) {
        failed += 1;
      } finally {
        activeByAccount[task.fromAccountId] =
            (activeByAccount[task.fromAccountId] ?? 1) - 1;
      }
    }
    return EmailOutboxQueueResult(
      attempted: attempted,
      sent: sent,
      failed: failed,
      skipped: skipped,
    );
  }

  Future<bool> _canSendTask(String userId, EmailOutboxTask task) async {
    if (!await _outboxRepository.dependenciesSatisfied(userId, task)) {
      return false;
    }
    if (task.packageRole.priority <=
        EmailOutboxPackageRole.keyCrossCheck.priority) {
      return true;
    }
    final keyPackage = await _outboxRepository.keyPackageFor(userId, task);
    if (keyPackage == null) return true;
    return keyPackage.status == EmailOutboxTaskStatus.sent;
  }

  Future<int> clearHistory({
    required String userId,
    required Set<EmailOutboxTaskStatus> statuses,
    int? olderThanMillis,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tasks = await _outboxRepository.listTasks(userId);
    var removed = 0;
    for (final task in tasks) {
      final oldEnough = olderThanMillis == null ||
          now - task.updatedAt >= olderThanMillis ||
          now - task.createdAt >= olderThanMillis;
      if (statuses.contains(task.status) && oldEnough) {
        await _outboxRepository.deleteTask(userId, task.id);
        removed += 1;
      }
    }
    return removed;
  }
}
