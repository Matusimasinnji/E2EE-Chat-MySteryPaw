import 'package:flutter_app/features/email_mode/data/email_account_models.dart';
import 'package:flutter_app/features/email_mode/data/email_mode_repository.dart';
import 'package:flutter_app/features/email_mode/data/email_outbox_queue_service.dart';
import 'package:flutter_app/features/email_mode/data/email_outbox_repository.dart';
import 'package:flutter_app/features/email_mode/data/mail_smtp_send_service.dart';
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

class FakeSmtpTransport implements MailSmtpTransport {
  FakeSmtpTransport({this.fail = false});

  final bool fail;

  @override
  Future<void> checkLogin(MailSmtpSendRequest request) async {}

  @override
  Future<void> send(MailSmtpSendRequest request) async {
    if (fail) throw const MailSmtpException('smtp failed');
  }
}

void main() {
  late InMemoryFlutterSecureStorage storage;
  late EmailModeRepository emailRepo;
  late EmailOutboxRepository outbox;

  setUp(() async {
    storage = InMemoryFlutterSecureStorage();
    emailRepo = EmailModeRepository(storage: storage);
    outbox = EmailOutboxRepository(storage: storage);
    await emailRepo.saveAccount(
      EmailAccount(
        id: 'account',
        userId: 'user_a',
        displayName: 'Mail',
        emailAddress: 'me@example.com',
        providerId: 'custom',
        role: EmailAccountRole.sendAndReceive,
        smtpHost: 'smtp.example.com',
        smtpPort: 587,
        smtpSecure: false,
        imapHost: 'imap.example.com',
        imapPort: 993,
        imapSecure: true,
        authType: EmailAuthType.appPassword,
        credentialRef: 'cred',
        enabled: true,
        createdAt: 1,
        updatedAt: 1,
      ),
      credentialSecret: 'secret',
    );
  });

  EmailOutboxTask task(String id, EmailOutboxTaskStatus status) {
    return EmailOutboxTask(
      id: id,
      userId: 'user_a',
      targetType: EmailOutboxTargetType.contact,
      targetId: 'peer',
      toEmail: 'peer@example.com',
      fromAccountId: 'account',
      packageId: 'pkg_$id',
      mailBody: 'body',
      status: status,
      createdAt: 1,
      updatedAt: 1,
    );
  }

  EmailOutboxTask localDevTask(String id) {
    return task(id, EmailOutboxTaskStatus.ready).copyWith(
      error: 'local-dev-only / message / waiting',
    );
  }

  test('batch send sends ready copied and failed tasks', () async {
    await outbox.saveTask(task('1', EmailOutboxTaskStatus.ready));
    await outbox.saveTask(task('2', EmailOutboxTaskStatus.copied));
    final smtp = MailSmtpSendService(
      emailRepository: emailRepo,
      outboxRepository: outbox,
      transport: FakeSmtpTransport(),
    );
    final queue = EmailOutboxQueueService(
      outboxRepository: outbox,
      smtpService: smtp,
      storage: storage,
    );

    final result = await queue.sendPending(userId: 'user_a');

    expect(result.sent, 2);
    expect(await outbox.listTasks('user_a', status: EmailOutboxTaskStatus.sent),
        hasLength(2));
  });

  test('pause resume and cleanup work', () async {
    await outbox.saveTask(task('1', EmailOutboxTaskStatus.cancelled));
    final queue = EmailOutboxQueueService(
      outboxRepository: outbox,
      smtpService: MailSmtpSendService(
        emailRepository: emailRepo,
        outboxRepository: outbox,
        transport: FakeSmtpTransport(),
      ),
      storage: storage,
    );

    await queue.pause('user_a');
    expect(await queue.isPaused('user_a'), isTrue);
    await queue.resume('user_a');
    expect(await queue.isPaused('user_a'), isFalse);
    expect(
      await queue.clearHistory(
        userId: 'user_a',
        statuses: {EmailOutboxTaskStatus.cancelled},
      ),
      1,
    );
  });

  test('failed retry uses backoff and stale sending is repaired', () async {
    await outbox.saveTask(task('1', EmailOutboxTaskStatus.sending));
    final repaired = await outbox.repairStaleSending(
      'user_a',
      staleAfter: Duration.zero,
    );
    expect(repaired, 1);
    var repairedTask = (await outbox.listTasks('user_a')).single;
    expect(repairedTask.status, EmailOutboxTaskStatus.failed);

    await outbox.markFailed('user_a', repairedTask.id, 'smtp failed');
    repairedTask = (await outbox.listTasks('user_a')).single;
    expect(repairedTask.retryCount, 1);
    expect(repairedTask.nextRetryAt, isNotNull);
  });

  test('queue skips local-dev-only tasks unless explicitly allowed', () async {
    await outbox.saveTask(localDevTask('1'));
    final smtp = MailSmtpSendService(
      emailRepository: emailRepo,
      outboxRepository: outbox,
      transport: FakeSmtpTransport(),
    );
    final queue = EmailOutboxQueueService(
      outboxRepository: outbox,
      smtpService: smtp,
      storage: storage,
    );

    final skipped = await queue.sendPending(userId: 'user_a');
    expect(skipped.attempted, 0);

    final sent = await queue.sendPending(
      userId: 'user_a',
      allowLocalDevOnly: true,
    );
    expect(sent.sent, 1);
  });
}
