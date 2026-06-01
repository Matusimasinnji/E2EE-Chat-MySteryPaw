import '../../conversations/data/conversation_cache_repository.dart';
import 'email_account_models.dart';
import 'email_mode_repository.dart';
import 'email_outbox_repository.dart';
import 'mail_imap_receive_service.dart';
import 'mail_package_import_store.dart';
import 'mail_smtp_send_service.dart';

class MailDiagnosticResult {
  const MailDiagnosticResult({
    required this.step,
    required this.ok,
    required this.message,
  });

  final String step;
  final bool ok;
  final String message;
}

class MailDiagnosticsService {
  MailDiagnosticsService({
    required EmailModeRepository emailRepository,
    required ConversationCacheRepository conversationCache,
    MailSmtpTransport? smtpTransport,
    MailImapTransport? imapTransport,
  })  : _emailRepository = emailRepository,
        _conversationCache = conversationCache,
        _smtpTransport = smtpTransport,
        _imapTransport = imapTransport;

  final EmailModeRepository _emailRepository;
  final ConversationCacheRepository _conversationCache;
  final MailSmtpTransport? _smtpTransport;
  final MailImapTransport? _imapTransport;

  Future<List<MailDiagnosticResult>> diagnose({
    required EmailAccount account,
    int scanLimit = 20,
  }) async {
    final results = <MailDiagnosticResult>[];
    try {
      await MailSmtpSendService(
        emailRepository: _emailRepository,
        outboxRepository: _NoopOutboxRepository(),
        transport: _smtpTransport,
      ).testLogin(account: account);
      results.add(const MailDiagnosticResult(
        step: 'SMTP 登录',
        ok: true,
        message: 'SMTP 登录可用。',
      ));
    } catch (error) {
      results.add(MailDiagnosticResult(
        step: 'SMTP 登录',
        ok: false,
        message: humanizeError(error),
      ));
    }

    try {
      final scan = await MailImapReceiveService(
        emailRepository: _emailRepository,
        importStore: MailPackageImportStore(),
        conversationCache: _conversationCache,
        transport: _imapTransport,
      ).scanAccount(
        userId: account.userId,
        account: account,
        limit: scanLimit,
      );
      results.add(MailDiagnosticResult(
        step: 'IMAP 扫描',
        ok: true,
        message: '扫描 ${scan.scannedMessages} 封，找到 ${scan.foundPackages} 个邮箱包。',
      ));
    } catch (error) {
      results.add(MailDiagnosticResult(
        step: 'IMAP 扫描',
        ok: false,
        message: humanizeError(error),
      ));
    }
    return results;
  }

  static String humanizeError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('auth') ||
        text.contains('login') ||
        text.contains('535') ||
        text.contains('password') ||
        text.contains('credential')) {
      return '认证失败：请检查邮箱密码/授权码，部分服务商需要应用专用密码。';
    }
    if (text.contains('imap') && text.contains('disabled')) {
      return 'IMAP 未启用：请在邮箱服务商后台开启 IMAP。';
    }
    if (text.contains('smtp') && text.contains('disabled')) {
      return 'SMTP 未启用：请在邮箱服务商后台开启 SMTP。';
    }
    if (text.contains('tls') || text.contains('ssl')) {
      return 'TLS 失败：请检查 SSL/STARTTLS、端口和服务商要求。';
    }
    if (text.contains('timeout') || text.contains('timed out')) {
      return '服务器超时：请检查网络、主机和端口。';
    }
    if (text.contains('rate') || text.contains('too many')) {
      return '频率限制：服务商暂时限制登录或发送，请稍后重试。';
    }
    if (text.contains('socket') || text.contains('host')) {
      return '连接失败：DNS/网络/服务器地址可能不可用。';
    }
    return '邮箱诊断失败：${error.toString()}';
  }
}

class _NoopOutboxRepository extends EmailOutboxRepository {
  _NoopOutboxRepository();
}
