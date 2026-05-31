import 'package:flutter_app/features/email_mode/data/email_account_models.dart';
import 'package:flutter_app/features/email_mode/data/email_mode_repository.dart';
import 'package:flutter_app/features/email_mode/data/email_outbox_repository.dart';
import 'package:flutter_app/features/email_mode/data/mail_smtp_send_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async =>
      _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
      return;
    }
    _store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    WindowsOptions? wOptions,
    MacOsOptions? mOptions,
  }) async {
    _store.remove(key);
  }
}

class FakeSmtpTransport implements MailSmtpTransport {
  FakeSmtpTransport({this.throwOnSend = false});

  final bool throwOnSend;
  MailSmtpSendRequest? lastRequest;

  @override
  Future<void> checkLogin(MailSmtpSendRequest request) async {
    lastRequest = request;
  }

  @override
  Future<void> send(MailSmtpSendRequest request) async {
    lastRequest = request;
    if (throwOnSend) {
      throw const MailSmtpException('smtp unavailable');
    }
  }
}

void main() {
  late InMemoryFlutterSecureStorage storage;
  late EmailModeRepository emailRepository;
  late EmailOutboxRepository outboxRepository;

  setUp(() {
    storage = InMemoryFlutterSecureStorage();
    emailRepository = EmailModeRepository(storage: storage);
    outboxRepository = EmailOutboxRepository(storage: storage);
  });

  EmailAccount account({
    String id = 'account_1',
    EmailAccountRole role = EmailAccountRole.sendAndReceive,
    String smtpHost = 'smtp.example.com',
    int smtpPort = 587,
    bool enabled = true,
  }) {
    return EmailAccount(
      id: id,
      userId: 'user_a',
      displayName: 'Mail',
      emailAddress: 'me@example.com',
      providerId: 'custom',
      role: role,
      smtpHost: smtpHost,
      smtpPort: smtpPort,
      smtpSecure: false,
      imapHost: 'imap.example.com',
      imapPort: 993,
      imapSecure: true,
      authType: EmailAuthType.appPassword,
      credentialRef: 'cred_1',
      enabled: enabled,
      createdAt: 1,
      updatedAt: 1,
    );
  }

  EmailOutboxTask task(
      {EmailOutboxTaskStatus status = EmailOutboxTaskStatus.ready}) {
    return EmailOutboxTask(
      id: 'task_1',
      userId: 'user_a',
      targetType: EmailOutboxTargetType.customRecipient,
      targetId: 'recipient_1',
      toEmail: 'peer@example.com',
      fromAccountId: 'account_1',
      packageId: 'pkg_1',
      mailBody: 'body',
      status: status,
      createdAt: 1,
      updatedAt: 1,
    );
  }

  test('missing SMTP configuration fails', () async {
    await emailRepository.saveAccount(
      account(smtpHost: ''),
      credentialSecret: 'secret',
    );
    await outboxRepository.saveTask(task());

    final service = MailSmtpSendService(
      emailRepository: emailRepository,
      outboxRepository: outboxRepository,
      transport: FakeSmtpTransport(),
    );

    expect(
      service.sendTask(userId: 'user_a', taskId: 'task_1'),
      throwsA(isA<MailSmtpException>()),
    );
  });

  test('missing credential fails', () async {
    await emailRepository.saveAccount(account());
    await outboxRepository.saveTask(task());

    final service = MailSmtpSendService(
      emailRepository: emailRepository,
      outboxRepository: outboxRepository,
      transport: FakeSmtpTransport(),
    );

    expect(
      service.sendTask(userId: 'user_a', taskId: 'task_1'),
      throwsA(isA<MailSmtpException>()),
    );
  });

  test('receive only account cannot send', () async {
    await emailRepository.saveAccount(
      account(role: EmailAccountRole.receiveOnly),
      credentialSecret: 'secret',
    );
    await outboxRepository.saveTask(task());

    final service = MailSmtpSendService(
      emailRepository: emailRepository,
      outboxRepository: outboxRepository,
      transport: FakeSmtpTransport(),
    );

    expect(
      service.sendTask(userId: 'user_a', taskId: 'task_1'),
      throwsA(isA<MailSmtpException>()),
    );
  });

  test('fake transport success marks task sent', () async {
    final transport = FakeSmtpTransport();
    await emailRepository.saveAccount(account(), credentialSecret: 'secret');
    await outboxRepository.saveTask(task(status: EmailOutboxTaskStatus.copied));

    final service = MailSmtpSendService(
      emailRepository: emailRepository,
      outboxRepository: outboxRepository,
      transport: transport,
    );
    await service.sendTask(userId: 'user_a', taskId: 'task_1');

    final updated = (await outboxRepository.listTasks('user_a')).single;
    expect(updated.status, EmailOutboxTaskStatus.sent);
    expect(transport.lastRequest?.to, 'peer@example.com');
  });

  test('SMTP exception marks task failed', () async {
    await emailRepository.saveAccount(account(), credentialSecret: 'secret');
    await outboxRepository.saveTask(task(status: EmailOutboxTaskStatus.failed));

    final service = MailSmtpSendService(
      emailRepository: emailRepository,
      outboxRepository: outboxRepository,
      transport: FakeSmtpTransport(throwOnSend: true),
    );

    await expectLater(
      service.sendTask(userId: 'user_a', taskId: 'task_1'),
      throwsA(isA<MailSmtpException>()),
    );
    final updated = (await outboxRepository.listTasks('user_a')).single;
    expect(updated.status, EmailOutboxTaskStatus.failed);
    expect(updated.error, contains('smtp unavailable'));
  });
}
