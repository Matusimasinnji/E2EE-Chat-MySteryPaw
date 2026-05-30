import 'package:flutter_app/features/conversations/data/conversation_local_settings.dart';
import 'package:flutter_app/features/email_mode/data/email_account_models.dart';
import 'package:flutter_app/features/email_mode/data/email_mode_settings.dart';
import 'package:flutter_app/features/email_mode/data/mail_transport_service.dart';
import 'package:flutter_test/flutter_test.dart';

EmailAccount account(String id, EmailAccountRole role) {
  return EmailAccount(
    id: id,
    userId: 'user_a',
    displayName: id,
    emailAddress: '$id@example.com',
    providerId: 'custom',
    role: role,
    smtpHost: 'smtp.example.com',
    smtpPort: 587,
    smtpSecure: false,
    imapHost: 'imap.example.com',
    imapPort: 993,
    imapSecure: true,
    authType: EmailAuthType.appPassword,
    credentialRef: 'cred_$id',
    enabled: true,
    createdAt: 1,
    updatedAt: 1,
  );
}

void main() {
  test('email account roles enforce send/receive capability', () {
    expect(EmailAccountRole.sendOnly.canSend, isTrue);
    expect(EmailAccountRole.sendOnly.canReceive, isFalse);
    expect(EmailAccountRole.receiveOnly.canSend, isFalse);
    expect(EmailAccountRole.receiveOnly.canReceive, isTrue);
    expect(EmailAccountRole.sendAndReceive.canSend, isTrue);
    expect(EmailAccountRole.sendAndReceive.canReceive, isTrue);
  });

  test('strict key cross check requires enough send accounts', () {
    expect(
      EmailModeConfigurationStatus.fromAccounts(
        accounts: [account('one', EmailAccountRole.sendOnly)],
        keyCrossCheckMode: MailKeyCrossCheckMode.strict,
        receiptMode: MailReceiptMode.off,
      ).keyCrossCheckComplete,
      isFalse,
    );
    expect(
      EmailModeConfigurationStatus.fromAccounts(
        accounts: [
          account('one', EmailAccountRole.sendOnly),
          account('two', EmailAccountRole.sendOnly),
          account('three', EmailAccountRole.sendAndReceive),
        ],
        keyCrossCheckMode: MailKeyCrossCheckMode.strict,
        receiptMode: MailReceiptMode.off,
      ).keyCrossCheckComplete,
      isTrue,
    );
  });

  test('local health check validates role-specific SMTP/IMAP requirements', () {
    final sendOnly = account('one', EmailAccountRole.sendOnly).copyWith(
      imapHost: '',
      imapPort: 0,
    );
    final sendResult = const MailTransportService().checkAccountConfiguration(
      sendOnly,
      hasCredential: true,
    );
    expect(sendResult.isUsable, isTrue);
    expect(sendResult.canSend, isTrue);
    expect(sendResult.canReceive, isFalse);

    final receiveOnly = account('two', EmailAccountRole.receiveOnly).copyWith(
      smtpHost: '',
      smtpPort: 0,
    );
    final receiveResult =
        const MailTransportService().checkAccountConfiguration(
      receiveOnly,
      hasCredential: true,
    );
    expect(receiveResult.isUsable, isTrue);
    expect(receiveResult.canSend, isFalse);
    expect(receiveResult.canReceive, isTrue);

    final missingCredential =
        const MailTransportService().checkAccountConfiguration(
      account('three', EmailAccountRole.sendAndReceive),
      hasCredential: false,
    );
    expect(missingCredential.isUsable, isFalse);
    expect(missingCredential.message, contains('凭据未保存'));
  });
}
