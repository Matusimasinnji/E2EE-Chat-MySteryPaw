import '../../conversations/data/conversation_local_settings.dart';
import 'email_account_models.dart';

class EmailModeConfigurationStatus {
  const EmailModeConfigurationStatus({
    required this.sendAccountCount,
    required this.receiveAccountCount,
    required this.keyCrossCheckMode,
    required this.receiptMode,
  });

  final int sendAccountCount;
  final int receiveAccountCount;
  final MailKeyCrossCheckMode keyCrossCheckMode;
  final MailReceiptMode receiptMode;

  bool get hasSendAccount => sendAccountCount > 0;
  bool get hasReceiveAccount => receiveAccountCount > 0;

  bool get keyCrossCheckComplete {
    return switch (keyCrossCheckMode) {
      MailKeyCrossCheckMode.off => true,
      MailKeyCrossCheckMode.standard => sendAccountCount >= 2,
      MailKeyCrossCheckMode.strict => sendAccountCount >= 3,
    };
  }

  String get summary {
    if (!hasSendAccount && !hasReceiveAccount) return '未配置邮箱账号';
    if (!keyCrossCheckComplete) return '密钥交叉验证配置不完整';
    return '配置可用';
  }

  factory EmailModeConfigurationStatus.fromAccounts({
    required List<EmailAccount> accounts,
    required MailKeyCrossCheckMode keyCrossCheckMode,
    required MailReceiptMode receiptMode,
  }) {
    final enabled = accounts.where((account) => account.enabled).toList();
    return EmailModeConfigurationStatus(
      sendAccountCount: enabled.where((account) => account.role.canSend).length,
      receiveAccountCount:
          enabled.where((account) => account.role.canReceive).length,
      keyCrossCheckMode: keyCrossCheckMode,
      receiptMode: receiptMode,
    );
  }
}
