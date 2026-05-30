import 'email_account_models.dart';
import 'mail_package_codec.dart';
import 'mail_package_models.dart';

enum MailSendTargetStrategy {
  defaultOnly,
  allVerified,
  selected,
}

class MailTransportHealthResult {
  const MailTransportHealthResult({
    required this.canSend,
    required this.canReceive,
    required this.smtpConfigured,
    required this.imapConfigured,
    required this.credentialConfigured,
    required this.message,
  });

  final bool canSend;
  final bool canReceive;
  final bool smtpConfigured;
  final bool imapConfigured;
  final bool credentialConfigured;
  final String message;

  bool get isUsable {
    final sendOk = !canSend || smtpConfigured;
    final receiveOk = !canReceive || imapConfigured;
    return credentialConfigured && sendOk && receiveOk;
  }
}

class MailTransportService {
  const MailTransportService();

  String subject({bool debug = false}) {
    return debug ? MailPackageCodec.debugSubject : MailPackageCodec.subject;
  }

  String buildBody(MailPackageEnvelope envelope) {
    return MailPackageCodec().buildMailBody(envelope);
  }

  List<ContactEmailAddress> selectContactSendTargets(
    List<ContactEmailAddress> emails, {
    MailSendTargetStrategy strategy = MailSendTargetStrategy.defaultOnly,
    Set<String> selectedEmailIds = const {},
  }) {
    final sendable = emails
        .where((email) => !email.disabled && email.canSendToThisAddress)
        .toList(growable: false);
    return switch (strategy) {
      MailSendTargetStrategy.defaultOnly => sendable
          .where((email) => email.isDefaultSendTarget)
          .take(1)
          .toList(growable: false),
      MailSendTargetStrategy.allVerified =>
        sendable.where((email) => email.verified).toList(growable: false),
      MailSendTargetStrategy.selected => sendable
          .where((email) => selectedEmailIds.contains(email.id))
          .toList(growable: false),
    };
  }

  MailTransportHealthResult checkAccountConfiguration(
    EmailAccount account, {
    bool hasCredential = false,
  }) {
    final canSend = account.enabled && account.role.canSend;
    final canReceive = account.enabled && account.role.canReceive;
    final smtpConfigured = account.smtpHost.trim().isNotEmpty &&
        account.smtpPort > 0 &&
        account.smtpPort <= 65535;
    final imapConfigured = account.imapHost.trim().isNotEmpty &&
        account.imapPort > 0 &&
        account.imapPort <= 65535;
    final missing = <String>[
      if (!account.enabled) '账号已停用',
      if (canSend && !smtpConfigured) 'SMTP 未配置',
      if (canReceive && !imapConfigured) 'IMAP 未配置',
      if (!hasCredential) '凭据未保存',
    ];
    return MailTransportHealthResult(
      canSend: canSend,
      canReceive: canReceive,
      smtpConfigured: smtpConfigured,
      imapConfigured: imapConfigured,
      credentialConfigured: hasCredential,
      message: missing.isEmpty ? '本地配置完整，等待 SMTP/IMAP 接入。' : missing.join('；'),
    );
  }
}
