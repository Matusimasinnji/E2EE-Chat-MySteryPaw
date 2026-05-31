import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../../features/conversations/data/conversation_cache_repository.dart';
import '../../../features/conversations/data/conversation_local_settings.dart';
import '../../../features/settings/presentation/widgets/settings_group.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_mode_settings.dart';
import '../data/email_outbox_repository.dart';
import '../data/email_provider_presets.dart';
import '../data/mail_imap_receive_service.dart';
import '../data/mail_package_import_store.dart';
import '../data/mail_smtp_send_service.dart';
import '../data/mail_transport_service.dart';

class EmailModePage extends ConsumerStatefulWidget {
  const EmailModePage({super.key});

  @override
  ConsumerState<EmailModePage> createState() => _EmailModePageState();
}

class _EmailModePageState extends ConsumerState<EmailModePage> {
  late Future<_EmailModeSettingsSnapshot> _settingsFuture;

  @override
  void initState() {
    super.initState();
    _settingsFuture = _loadSettings();
  }

  Future<_EmailModeSettingsSnapshot> _loadSettings() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return const _EmailModeSettingsSnapshot();
    final settings = ref.read(conversationLocalSettingsProvider);
    return _EmailModeSettingsSnapshot(
      enabled: await settings.emailModeEnabled(userId),
      receiptMode: await settings.mailReceiptMode(userId),
      keyCrossCheckMode: await settings.mailKeyCrossCheckMode(userId),
      strictVerification: await settings.mailStrictVerificationEnabled(userId),
      privacySubject: await settings.mailPrivacySubjectEnabled(userId),
      paddingMode: await settings.mailPackagePaddingMode(userId),
    );
  }

  void _reloadSettings() {
    setState(() => _settingsFuture = _loadSettings());
  }

  Future<void> _setEnabled(bool enabled) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setEmailModeEnabled(userId, enabled);
    ref.invalidate(emailModeEnabledProvider(userId));
    _reloadSettings();
  }

  Future<void> _setReceiptMode(MailReceiptMode mode) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setMailReceiptMode(userId, mode);
    _reloadSettings();
  }

  Future<void> _setCrossCheckMode(MailKeyCrossCheckMode mode) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setMailKeyCrossCheckMode(userId, mode);
    _reloadSettings();
  }

  Future<void> _setStrictVerification(bool enabled) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setMailStrictVerificationEnabled(userId, enabled);
    _reloadSettings();
  }

  Future<void> _setPrivacySubject(bool enabled) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setMailPrivacySubjectEnabled(userId, enabled);
    _reloadSettings();
  }

  Future<void> _setPaddingMode(MailPackagePaddingMode mode) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setMailPackagePaddingMode(userId, mode);
    _reloadSettings();
  }

  Future<void> _checkAccount(EmailAccount account) async {
    final repository = ref.read(emailModeRepositoryProvider);
    final credential = await repository.readCredential(account.credentialRef);
    final result = const MailTransportService().checkAccountConfiguration(
      account,
      hasCredential: credential != null && credential.isNotEmpty,
    );
    await repository.updateAccountHealth(
      account,
      localCheckAt: DateTime.now().millisecondsSinceEpoch,
      lastError: result.message,
    );
    ref.invalidate(emailAccountsProvider);
    _showSnack(result.message);
  }

  Future<void> _testSmtpLogin(EmailAccount account) async {
    try {
      await MailSmtpSendService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        outboxRepository: ref.read(emailOutboxRepositoryProvider),
      ).testLogin(account: account);
      ref.invalidate(emailAccountsProvider);
      _showSnack('SMTP 登录测试成功。');
    } catch (error) {
      ref.invalidate(emailAccountsProvider);
      _showSnack('SMTP 登录测试失败：$error');
    }
  }

  Future<void> _testImapLogin(EmailAccount account) async {
    try {
      await MailImapReceiveService(
        emailRepository: ref.read(emailModeRepositoryProvider),
        importStore: MailPackageImportStore(),
        conversationCache: ref.read(conversationCacheRepositoryProvider),
      ).testLogin(account: account);
      ref.invalidate(emailAccountsProvider);
      _showSnack('IMAP 登录测试成功。');
    } catch (error) {
      ref.invalidate(emailAccountsProvider);
      _showSnack('IMAP 登录测试失败：$error');
    }
  }

  Future<void> _setDefaultSender(EmailAccount account) async {
    if (!account.role.canSend) {
      _showSnack('只收件账号不能设为默认发件账号');
      return;
    }
    await ref.read(emailModeRepositoryProvider).saveAccount(
          account.copyWith(
            enabled: true,
            isDefaultSender: true,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    ref.invalidate(emailAccountsProvider);
  }

  Future<void> _deleteAccount(EmailAccount account) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除邮箱账号？'),
        content: Text('将删除 ${account.emailAddress} 及其本地凭据引用。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(emailModeRepositoryProvider)
        .deleteAccount(account.userId, account.id);
    ref.invalidate(emailAccountsProvider);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(emailAccountsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('邮箱模式设置')),
      body: FutureBuilder<_EmailModeSettingsSnapshot>(
        future: _settingsFuture,
        builder: (context, settingsSnapshot) {
          final settings =
              settingsSnapshot.data ?? const _EmailModeSettingsSnapshot();
          return accounts.when(
            data: (items) => _EmailModeContent(
              settings: settings,
              accounts: items,
              onEnabledChanged: _setEnabled,
              onAddAccount: () => context.push('/email-mode/accounts/new'),
              onEditAccount: (account) =>
                  context.push('/email-mode/accounts/${account.id}/edit'),
              onDeleteAccount: _deleteAccount,
              onCheckAccount: _checkAccount,
              onTestSmtpLogin: _testSmtpLogin,
              onTestImapLogin: _testImapLogin,
              onSetDefaultSender: _setDefaultSender,
              onReceiptModeChanged: _setReceiptMode,
              onCrossCheckModeChanged: _setCrossCheckMode,
              onStrictVerificationChanged: _setStrictVerification,
              onPrivacySubjectChanged: _setPrivacySubject,
              onPaddingModeChanged: _setPaddingMode,
              onOpenImport: () => context.push('/email-mode/import'),
            ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(child: Text('加载失败：$error')),
          );
        },
      ),
    );
  }
}

class _EmailModeContent extends StatelessWidget {
  const _EmailModeContent({
    required this.settings,
    required this.accounts,
    required this.onEnabledChanged,
    required this.onAddAccount,
    required this.onEditAccount,
    required this.onDeleteAccount,
    required this.onCheckAccount,
    required this.onTestSmtpLogin,
    required this.onTestImapLogin,
    required this.onSetDefaultSender,
    required this.onReceiptModeChanged,
    required this.onCrossCheckModeChanged,
    required this.onStrictVerificationChanged,
    required this.onPrivacySubjectChanged,
    required this.onPaddingModeChanged,
    required this.onOpenImport,
  });

  final _EmailModeSettingsSnapshot settings;
  final List<EmailAccount> accounts;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onAddAccount;
  final ValueChanged<EmailAccount> onEditAccount;
  final ValueChanged<EmailAccount> onDeleteAccount;
  final ValueChanged<EmailAccount> onCheckAccount;
  final ValueChanged<EmailAccount> onTestSmtpLogin;
  final ValueChanged<EmailAccount> onTestImapLogin;
  final ValueChanged<EmailAccount> onSetDefaultSender;
  final ValueChanged<MailReceiptMode> onReceiptModeChanged;
  final ValueChanged<MailKeyCrossCheckMode> onCrossCheckModeChanged;
  final ValueChanged<bool> onStrictVerificationChanged;
  final ValueChanged<bool> onPrivacySubjectChanged;
  final ValueChanged<MailPackagePaddingMode> onPaddingModeChanged;
  final VoidCallback onOpenImport;

  @override
  Widget build(BuildContext context) {
    final config = EmailModeConfigurationStatus.fromAccounts(
      accounts: accounts,
      keyCrossCheckMode: settings.keyCrossCheckMode,
      receiptMode: settings.receiptMode,
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SettingsGroup(
          title: '启用邮箱模式',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.alternate_email_outlined),
              title: const Text('启用邮箱模式'),
              subtitle: const Text('开启后可通过邮箱发送和接收端到端加密包。'),
              value: settings.enabled,
              onChanged: onEnabledChanged,
            ),
          ],
        ),
        SettingsGroup(
          title: '邮箱账号',
          children: [
            SettingsRow(
              title: '添加邮箱账号',
              subtitle: '选择服务商预设或手动配置 SMTP/IMAP',
              leading: const Icon(Icons.add_circle_outline),
              onTap: onAddAccount,
            ),
            if (accounts.isEmpty)
              const SettingsRow(
                title: '暂无邮箱账号',
                subtitle: '添加账号后，邮箱工作台才能生成发件任务。',
                leading: Icon(Icons.info_outline),
              )
            else
              for (final account in accounts)
                ListTile(
                  leading: const Icon(Icons.alternate_email_outlined),
                  title: Text(account.emailAddress),
                  subtitle: Text(
                    [
                      emailProviderPresetById(account.providerId).name,
                      account.role.label,
                      account.enabled ? '启用' : '停用',
                      if (account.isDefaultSender) '默认发件',
                      account.healthStatus.label,
                    ].join(' / '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') onEditAccount(account);
                      if (value == 'check') onCheckAccount(account);
                      if (value == 'smtp') onTestSmtpLogin(account);
                      if (value == 'imap') onTestImapLogin(account);
                      if (value == 'default') onSetDefaultSender(account);
                      if (value == 'delete') onDeleteAccount(account);
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'smtp', child: Text('测试 SMTP 登录')),
                      PopupMenuItem(value: 'imap', child: Text('测试 IMAP 登录')),
                      PopupMenuItem(value: 'edit', child: Text('编辑账号')),
                      PopupMenuItem(value: 'check', child: Text('检查本地配置')),
                      PopupMenuItem(value: 'default', child: Text('设为默认发件')),
                      PopupMenuItem(value: 'delete', child: Text('删除账号')),
                    ],
                  ),
                ),
            const ListTile(
              leading: Icon(Icons.wifi_tethering_off_outlined),
              title: Text('真实连接测试'),
              subtitle: Text('测试 SMTP 登录 / 测试 IMAP 登录 / 发送测试邮件：待接入真实邮件库'),
              enabled: false,
            ),
          ],
        ),
        SettingsGroup(
          title: '默认发送/接收策略',
          children: [
            SettingsRow(
              title: '账号状态',
              subtitle:
                  '${accounts.length} 个账号，${config.sendAccountCount} 个可发件，${config.receiveAccountCount} 个可收件',
              leading: const Icon(Icons.rule_outlined),
            ),
            SettingsRow(
              title: '配置完整性',
              subtitle: config.summary,
              leading: const Icon(Icons.verified_outlined),
            ),
          ],
        ),
        SettingsGroup(
          title: '联系人邮箱策略',
          children: const [
            SettingsRow(
              title: '联系人多邮箱',
              subtitle: '联系人邮箱资料在联系人资料页维护，邮箱工作台会读取默认发信目标。',
              leading: Icon(Icons.contacts_outlined),
            ),
            SettingsRow(
              title: '自定义收件人',
              subtitle: '请在“邮箱”主 Tab 中添加，设置页不重复维护。',
              leading: Icon(Icons.alternate_email_outlined),
            ),
          ],
        ),
        SettingsGroup(
          title: '隐私与安全',
          children: [
            for (final mode in MailReceiptMode.values)
              ListTile(
                leading: Icon(
                  settings.receiptMode == mode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(_receiptLabel(mode)),
                onTap: () => onReceiptModeChanged(mode),
              ),
            for (final mode in MailKeyCrossCheckMode.values)
              ListTile(
                leading: Icon(
                  settings.keyCrossCheckMode == mode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(_crossCheckLabel(mode)),
                onTap: () => onCrossCheckModeChanged(mode),
              ),
            SwitchListTile(
              secondary: const Icon(Icons.verified_user_outlined),
              title: const Text('严格验证模式'),
              subtitle: const Text('签名、hash、会话绑定或 hash 链失败时不直接显示。'),
              value: settings.strictVerification,
              onChanged: onStrictVerificationChanged,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.subject_outlined),
              title: const Text('隐藏邮件主题细节'),
              subtitle: const Text('正式邮件主题固定为 [E2EE-CHAT] PACKAGE。'),
              value: settings.privacySubject,
              onChanged: onPrivacySubjectChanged,
            ),
          ],
        ),
        SettingsGroup(
          title: '高级/调试',
          children: [
            for (final mode in MailPackagePaddingMode.values)
              ListTile(
                leading: Icon(
                  settings.paddingMode == mode
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(_paddingLabel(mode)),
                onTap: () => onPaddingModeChanged(mode),
              ),
            SettingsRow(
              title: '导入加密包',
              subtitle: '仅校验外层格式，尚未解密写入聊天。',
              leading: const Icon(Icons.input_outlined),
              onTap: onOpenImport,
            ),
          ],
        ),
      ],
    );
  }

  String _receiptLabel(MailReceiptMode mode) {
    return switch (mode) {
      MailReceiptMode.off => '安全收据：关闭',
      MailReceiptMode.manual => '安全收据：手动发送',
      MailReceiptMode.automatic => '安全收据：自动发送',
    };
  }

  String _crossCheckLabel(MailKeyCrossCheckMode mode) {
    return switch (mode) {
      MailKeyCrossCheckMode.off => '密钥交叉验证：关闭',
      MailKeyCrossCheckMode.standard => '密钥交叉验证：标准',
      MailKeyCrossCheckMode.strict => '密钥交叉验证：严格',
    };
  }

  String _paddingLabel(MailPackagePaddingMode mode) {
    return switch (mode) {
      MailPackagePaddingMode.off => '包大小填充：关闭',
      MailPackagePaddingMode.pad16kb => '包大小填充：16KB',
      MailPackagePaddingMode.pad64kb => '包大小填充：64KB',
      MailPackagePaddingMode.pad256kb => '包大小填充：256KB',
    };
  }
}

class _EmailModeSettingsSnapshot {
  const _EmailModeSettingsSnapshot({
    this.enabled = false,
    this.receiptMode = MailReceiptMode.off,
    this.keyCrossCheckMode = MailKeyCrossCheckMode.off,
    this.strictVerification = false,
    this.privacySubject = true,
    this.paddingMode = MailPackagePaddingMode.off,
  });

  final bool enabled;
  final MailReceiptMode receiptMode;
  final MailKeyCrossCheckMode keyCrossCheckMode;
  final bool strictVerification;
  final bool privacySubject;
  final MailPackagePaddingMode paddingMode;
}
