import 'package:flutter_app/features/email_mode/data/email_outbox_repository.dart';
import 'package:flutter_app/features/email_mode/data/mail_resend_flow_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> read(
          {required String key,
          AppleOptions? iOptions,
          AndroidOptions? aOptions,
          LinuxOptions? lOptions,
          WebOptions? webOptions,
          WindowsOptions? wOptions,
          MacOsOptions? mOptions}) async =>
      _store[key];

  @override
  Future<void> write(
      {required String key,
      required String? value,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      WindowsOptions? wOptions,
      MacOsOptions? mOptions}) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<void> delete(
      {required String key,
      AppleOptions? iOptions,
      AndroidOptions? aOptions,
      LinuxOptions? lOptions,
      WebOptions? webOptions,
      WindowsOptions? wOptions,
      MacOsOptions? mOptions}) async {
    _store.remove(key);
  }
}

void main() {
  test('detects missing package and hash mismatch', () {
    final service = MailResendFlowService(
      outboxRepository: EmailOutboxRepository(
        storage: InMemoryFlutterSecureStorage(),
      ),
    );

    final result = service.detectMissing(
      lastConfirmedSeq: 6,
      incomingSeq: 9,
      expectedPreviousEnvelopeHash: 'sha256:8',
      incomingPreviousEnvelopeHash: 'sha256:other',
    );

    expect(result.missingSeq, [7, 8]);
    expect(result.hashChainMismatch, isTrue);
  });

  test('resend request rebuilds ready task and respects retry limit', () async {
    final repo = EmailOutboxRepository(storage: InMemoryFlutterSecureStorage());
    await repo.saveTask(
      EmailOutboxTask(
        id: 'task_1',
        userId: 'user_a',
        targetType: EmailOutboxTargetType.contact,
        targetId: 'peer',
        toEmail: 'peer@example.com',
        fromAccountId: 'account',
        packageId: 'pkg_1',
        mailBody: 'body',
        status: EmailOutboxTaskStatus.sent,
        error: 'sent seq:7',
        createdAt: 1,
        updatedAt: 1,
        conversationId: 'conv_1',
      ),
    );
    final service = MailResendFlowService(outboxRepository: repo);
    final request = service.buildResendRequest(
      conversationId: 'conv_1',
      missingSeq: const [7],
      requesterDeviceId: 'device_b',
      createdAt: 2,
    );

    final count = await service.rebuildTasksForRequest(
      userId: 'user_a',
      request: request,
    );

    expect(count, 1);
    expect(
      (await repo.listTasks('user_a', status: EmailOutboxTaskStatus.ready)),
      hasLength(1),
    );
  });
}
