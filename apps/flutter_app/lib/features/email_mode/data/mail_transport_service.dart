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

class MailConnectivityTestResult {
  const MailConnectivityTestResult({
    required this.success,
    required this.message,
    this.error,
  });

  final bool success;
  final String message;
  final String? error;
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
      message: missing.isEmpty
          ? '本地配置完整；未连接 SMTP/IMAP，未发送或接收真实邮件。'
          : missing.join('；'),
    );
  }

  Future<MailConnectivityTestResult> checkSendConfiguration({
    required EmailAccount account,
    required String? credential,
    required String recipientEmail,
  }) async {
    final health = checkAccountConfiguration(
      account,
      hasCredential: credential != null && credential.isNotEmpty,
    );
    if (!account.role.canSend) {
      return const MailConnectivityTestResult(
        success: false,
        message: '当前邮箱账号不是发件账号',
        error: '账号角色未启用发件能力',
      );
    }
    if (recipientEmail.trim().isEmpty || !recipientEmail.contains('@')) {
      return const MailConnectivityTestResult(
        success: false,
        message: '缺少有效收件人',
        error: '请先在邮箱工作台中添加收件人邮箱',
      );
    }
    if (!health.isUsable) {
      return MailConnectivityTestResult(
        success: false,
        message: '本地配置检查未通过',
        error: health.message,
      );
    }
    return const MailConnectivityTestResult(
      success: true,
      message: '本地配置检查通过',
      error: '已检查发件账号、SMTP 配置、凭据引用和测试收件人。当前版本尚未接入真实 SMTP 发件库，不会发送实际邮件。',
    );
  }
}
