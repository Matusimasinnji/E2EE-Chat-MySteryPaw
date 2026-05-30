import 'email_account_models.dart';
import 'mail_package_codec.dart';
import 'mail_package_models.dart';

class MailTransportHealthResult {
  const MailTransportHealthResult({
    required this.canSend,
    required this.canReceive,
    required this.message,
  });

  final bool canSend;
  final bool canReceive;
  final String message;
}

class MailTransportService {
  const MailTransportService();

  String subject({bool debug = false}) {
    return debug ? MailPackageCodec.debugSubject : MailPackageCodec.subject;
  }

  String buildBody(MailPackageEnvelope envelope) {
    return MailPackageCodec().buildMailBody(envelope);
  }

  MailTransportHealthResult checkAccountRole(EmailAccount account) {
    return MailTransportHealthResult(
      canSend: account.enabled && account.role.canSend,
      canReceive: account.enabled && account.role.canReceive,
      message: '第一阶段仅完成账号配置与包生成；SMTP/IMAP 登录将在第二阶段接入。',
    );
  }
}
