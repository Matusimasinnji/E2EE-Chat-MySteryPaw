// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../../features/conversations/data/conversation_local_settings.dart';
import '../../../features/keys/data/device_key_repository.dart';
import '../../../features/settings/presentation/widgets/settings_group.dart';
import '../../../features/settings/presentation/widgets/test_action_row.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_mode_settings.dart';
import '../data/email_provider_presets.dart';
import '../data/mail_package_codec.dart';
import '../data/mail_package_security_service.dart';
import '../data/mail_transport_service.dart';

class EmailModePage extends ConsumerStatefulWidget {
  const EmailModePage({super.key});

  @override
  ConsumerState<EmailModePage> createState() => _EmailModePageState();
}

class _EmailModePageState extends ConsumerState<EmailModePage> {
  late Future<_EmailModeSettingsSnapshot> _settingsFuture;
  bool _testingMail = false;

  @override
  void initState() {
    super.initState();
    _settingsFuture = _loadSettings();
  }

  Future<_EmailModeSettingsSnapshot> _loadSettings() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) {
      return const _EmailModeSettingsSnapshot();
    }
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

  Future<void> _copySamplePackage() async {
    final codec = MailPackageCodec();
    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先生成本机身份密钥')),
        );
      }
      return;
    }
    final security = MailPackageSecurityService(codec: codec);
    final now = DateTime.now().millisecondsSinceEpoch;
    final bucket = security.createdAtBucket(now);
    final envelope = await security.signEnvelope(
      material: material,
      packageId: security.newPackageId(),
      routingHint: security.routingHint(
        routingSecret: 'local-sample-routing-secret',
        conversationId: 'local-sample-conversation',
        epochBucket: bucket,
      ),
      keyHint: security.keyHint(
        conversationSecret: 'local-sample-conversation-secret',
        keyVersion: 1,
      ),
      createdAtBucket: bucket,
      payloadCiphertext: 'sample_ciphertext',
      payloadNonce: 'sample_nonce',
    );
    await Clipboard.setData(ClipboardData(text: codec.buildMailBody(envelope)));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制示例加密包')),
      );
    }
  }

  Future<void> _addRecipient() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final emailController = TextEditingController();
    final remarkController = TextEditingController();
    final result = await showDialog<EmailRecipient>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加收件人'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '收件人邮箱'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: remarkController,
              decoration: const InputDecoration(labelText: '备注'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final email = emailController.text.trim();
              if (email.isEmpty || !email.contains('@')) return;
              final now = DateTime.now().millisecondsSinceEpoch;
              Navigator.of(context).pop(
                EmailRecipient(
                  id: _newId('mail_rcpt'),
                  userId: userId,
                  emailAddress: email,
                  remark: remarkController.text.trim(),
                  createdAt: now,
                  updatedAt: now,
                ),
              );
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    emailController.dispose();
    remarkController.dispose();
    if (result == null) return;
    await ref.read(emailModeRepositoryProvider).saveRecipient(result);
    ref.invalidate(emailRecipientsProvider);
  }

  Future<void> _testMailConnection(
    List<EmailAccount> accounts,
    List<EmailRecipient> recipients,
  ) async {
    if (_testingMail) return;
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty || recipients.isEmpty) {
      await _showTestResult(
        title: '邮件连通性测试',
        success: false,
        message: sendAccounts.isEmpty ? '没有可用发件邮箱' : '没有测试收件人',
        detail:
            sendAccounts.isEmpty ? '请先添加角色为“只发件”或“收发”的邮箱账号。' : '请先添加至少一个收件人邮箱。',
      );
      return;
    }
    setState(() => _testingMail = true);
    final repository = ref.read(emailModeRepositoryProvider);
    final account = sendAccounts.first;
    try {
      final credential = await repository.readCredential(account.credentialRef);
      final result = await const MailTransportService().testSendConfiguration(
        account: account,
        credential: credential,
        recipientEmail: recipients.first.emailAddress,
      );
      await repository.updateAccountHealth(
        account,
        lastSendSuccessAt:
            result.success ? DateTime.now().millisecondsSinceEpoch : null,
        lastError: result.success ? '' : (result.error ?? result.message),
      );
      ref.invalidate(emailAccountsProvider);
      if (!mounted) return;
      await _showTestResult(
        title: '邮件连通性测试',
        success: result.success,
        message: result.message,
        detail: result.error,
      );
    } catch (error) {
      if (!mounted) return;
      await _showTestResult(
        title: '邮件连通性测试',
        success: false,
        message: '邮件连接测试失败',
        detail: error.toString(),
      );
    } finally {
      if (mounted) setState(() => _testingMail = false);
    }
  }

  Future<void> _showTestResult({
    required String title,
    required bool success,
    required String message,
    String? detail,
  }) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  success ? Icons.check_circle_outline : Icons.error_outline,
                  color: success
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
              ],
            ),
            if (detail != null && detail.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(detail),
            ],
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${prefix}_$hex';
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(emailAccountsProvider);
    final recipients = ref.watch(emailRecipientsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('邮箱模式')),
      body: FutureBuilder<_EmailModeSettingsSnapshot>(
        future: _settingsFuture,
        builder: (context, settingsSnapshot) {
          final settings =
              settingsSnapshot.data ?? const _EmailModeSettingsSnapshot();
          return accounts.when(
            data: (items) => recipients.when(
              data: (recipientItems) => _EmailModeContent(
                settings: settings,
                accounts: items,
                recipients: recipientItems,
                onEnabledChanged: _setEnabled,
                onAddAccount: () => context.push('/email-mode/accounts/new'),
                onAddRecipient: _addRecipient,
                onDeleteRecipient: (recipient) async {
                  await ref
                      .read(emailModeRepositoryProvider)
                      .deleteRecipient(recipient.userId, recipient.id);
                  ref.invalidate(emailRecipientsProvider);
                },
                onDeleteAccount: (account) async {
                  await ref
                      .read(emailModeRepositoryProvider)
                      .deleteAccount(account.userId, account.id);
                  ref.invalidate(emailAccountsProvider);
                },
                onCheckAccount: (account) async {
                  final repository = ref.read(emailModeRepositoryProvider);
                  final credential =
                      await repository.readCredential(account.credentialRef);
                  final result =
                      const MailTransportService().checkAccountConfiguration(
                    account,
                    hasCredential: credential != null && credential.isNotEmpty,
                  );
                  await repository.updateAccountHealth(
                    account,
                    lastSendSuccessAt: result.isUsable && result.canSend
                        ? DateTime.now().millisecondsSinceEpoch
                        : null,
                    lastReceiveSuccessAt: result.isUsable && result.canReceive
                        ? DateTime.now().millisecondsSinceEpoch
                        : null,
                    lastError: result.isUsable ? '' : result.message,
                  );
                  ref.invalidate(emailAccountsProvider);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(result.message)),
                    );
                  }
                },
                onTestMailConnection: () => _testMailConnection(
                  items,
                  recipientItems,
                ),
                testingMail: _testingMail,
                onOpenImport: () => context.push('/email-mode/import'),
                onOpenChatCards: () => context.push('/email-mode/chat-cards'),
                onReceiptModeChanged: _setReceiptMode,
                onCrossCheckModeChanged: _setCrossCheckMode,
                onStrictVerificationChanged: _setStrictVerification,
                onPrivacySubjectChanged: _setPrivacySubject,
                onPaddingModeChanged: _setPaddingMode,
                onCopySamplePackage: _copySamplePackage,
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text('加载失败：$error')),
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
    required this.recipients,
    required this.onEnabledChanged,
    required this.onAddAccount,
    required this.onAddRecipient,
    required this.onDeleteRecipient,
    required this.onDeleteAccount,
    required this.onCheckAccount,
    required this.onTestMailConnection,
    required this.testingMail,
    required this.onOpenImport,
    required this.onOpenChatCards,
    required this.onReceiptModeChanged,
    required this.onCrossCheckModeChanged,
    required this.onStrictVerificationChanged,
    required this.onPrivacySubjectChanged,
    required this.onPaddingModeChanged,
    required this.onCopySamplePackage,
  });

  final _EmailModeSettingsSnapshot settings;
  final List<EmailAccount> accounts;
  final List<EmailRecipient> recipients;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onAddAccount;
  final VoidCallback onAddRecipient;
  final ValueChanged<EmailRecipient> onDeleteRecipient;
  final ValueChanged<EmailAccount> onDeleteAccount;
  final ValueChanged<EmailAccount> onCheckAccount;
  final VoidCallback onTestMailConnection;
  final bool testingMail;
  final VoidCallback onOpenImport;
  final VoidCallback onOpenChatCards;
  final ValueChanged<MailReceiptMode> onReceiptModeChanged;
  final ValueChanged<MailKeyCrossCheckMode> onCrossCheckModeChanged;
  final ValueChanged<bool> onStrictVerificationChanged;
  final ValueChanged<bool> onPrivacySubjectChanged;
  final ValueChanged<MailPackagePaddingMode> onPaddingModeChanged;
  final VoidCallback onCopySamplePackage;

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
          title: '',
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
          title: '收件人',
          children: [
            SettingsRow(
              title: '自定义收件人邮箱',
              subtitle:
                  recipients.isEmpty ? '未添加收件人' : '${recipients.length} 个收件人',
              leading: const Icon(Icons.alternate_email_outlined),
              onTap: onAddRecipient,
            ),
            for (final recipient in recipients)
              ListTile(
                leading: const Icon(Icons.mail_outline),
                title: Text(recipient.title),
                subtitle: Text(recipient.emailAddress),
                trailing: IconButton(
                  tooltip: '删除收件人',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => onDeleteRecipient(recipient),
                ),
              ),
            SettingsRow(
              title: '添加收件人',
              subtitle: '保存收件人邮箱和本地备注',
              leading: const Icon(Icons.add_circle_outline),
              onTap: onAddRecipient,
            ),
          ],
        ),
        SettingsGroup(
          title: '邮箱账号',
          children: [
            TestActionRow(
              title: '测试连接',
              subtitle: '验证发件账号、凭据引用和测试收件人，不会修改邮箱配置',
              icon: Icons.outgoing_mail,
              busy: testingMail,
              onPressed: onTestMailConnection,
            ),
            SettingsRow(
              title: '账号数量',
              subtitle:
                  '${accounts.length} 个账号，${config.sendAccountCount} 个可发件，${config.receiveAccountCount} 个可收件',
              leading: const Icon(Icons.mail_outline),
              onTap: onAddAccount,
            ),
            for (final account in accounts)
              ListTile(
                leading: const Icon(Icons.alternate_email_outlined),
                title: Text(account.emailAddress),
                subtitle: Text(
                  '${emailProviderPresetById(account.providerId).name} · ${account.role.label} · ${account.healthStatus.label}'
                  '${account.lastError == null ? '' : '\n${account.lastError}'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'check') onCheckAccount(account);
                    if (value == 'delete') onDeleteAccount(account);
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'check',
                      child: Text('检查配置'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('删除账号'),
                    ),
                  ],
                ),
              ),
            SettingsRow(
              title: '添加邮箱账号',
              subtitle: '选择预设服务商或自定义 SMTP/IMAP',
              leading: const Icon(Icons.add_circle_outline),
              onTap: onAddAccount,
            ),
          ],
        ),
        SettingsGroup(
          title: '邮箱服务提供商',
          children: [
            for (final preset in emailProviderPresets)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(preset.name),
                subtitle: Text(
                  '${preset.authHint} · ${preset.helpText}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
        SettingsGroup(
          title: '聊天卡片',
          children: [
            SettingsRow(
              title: '邮箱模式聊天卡片',
              subtitle: config.summary,
              leading: const Icon(Icons.forum_outlined),
              onTap: onOpenChatCards,
            ),
          ],
        ),
        SettingsGroup(
          title: '密钥交叉验证',
          children: [
            for (final mode in MailKeyCrossCheckMode.values)
              RadioListTile<MailKeyCrossCheckMode>(
                title: Text(_crossCheckLabel(mode)),
                subtitle: Text(_crossCheckDescription(mode)),
                value: mode,
                groupValue: settings.keyCrossCheckMode,
                onChanged: (value) {
                  if (value != null) onCrossCheckModeChanged(value);
                },
              ),
            if (!config.keyCrossCheckComplete)
              const ListTile(
                leading: Icon(Icons.warning_amber_outlined),
                title: Text('配置不完整'),
                subtitle: Text('标准模式至少 2 个可发件邮箱，严格模式至少 3 个可发件邮箱。'),
              ),
          ],
        ),
        SettingsGroup(
          title: '安全收据',
          children: [
            for (final mode in MailReceiptMode.values)
              RadioListTile<MailReceiptMode>(
                title: Text(_receiptLabel(mode)),
                value: mode,
                groupValue: settings.receiptMode,
                onChanged: (value) {
                  if (value != null) onReceiptModeChanged(value);
                },
              ),
            const ListTile(
              leading: Icon(Icons.receipt_long_outlined),
              title: Text('收据发送通道'),
              subtitle: Text('第一阶段保存收据模式；第二阶段接入同邮箱/其他发件邮箱策略。'),
            ),
          ],
        ),
        SettingsGroup(
          title: '验证策略',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.verified_outlined),
              title: const Text('严格验证模式'),
              subtitle: const Text('签名、hash、会话绑定或 hash 链失败时不直接显示。'),
              value: settings.strictVerification,
              onChanged: onStrictVerificationChanged,
            ),
            const ListTile(
              title: Text('严格模式规则'),
              subtitle: Text('缺包、签名失败、hash 链不连续、密钥交叉验证失败时进入拒绝或待验证区。'),
            ),
          ],
        ),
        SettingsGroup(
          title: '隐私增强',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.subject_outlined),
              title: const Text('邮件主题隐藏细节'),
              subtitle: const Text(MailPackageCodec.subject),
              value: settings.privacySubject,
              onChanged: onPrivacySubjectChanged,
            ),
            const ListTile(
              leading: Icon(Icons.article_outlined),
              title: Text('邮件正文统一模板'),
              subtitle: Text('默认开启且不可关闭，正文不暴露包类型或消息信息。'),
            ),
            for (final mode in MailPackagePaddingMode.values)
              RadioListTile<MailPackagePaddingMode>(
                title: Text(_paddingLabel(mode)),
                value: mode,
                groupValue: settings.paddingMode,
                onChanged: (value) {
                  if (value != null) onPaddingModeChanged(value);
                },
              ),
          ],
        ),
        SettingsGroup(
          title: '导入/导出',
          children: [
            SettingsRow(
              title: '复制示例加密包',
              subtitle: '使用统一主题和正文模板',
              leading: const Icon(Icons.copy_outlined),
              onTap: onCopySamplePackage,
            ),
            SettingsRow(
              title: '粘贴导入加密包',
              subtitle: '解析 BEGIN/END 包体并校验外层格式',
              leading: const Icon(Icons.input_outlined),
              onTap: onOpenImport,
            ),
            const SettingsRow(
              title: '从 .e2eepkg 文件导入',
              subtitle: '第二阶段接入文件选择与批量导入',
              leading: Icon(Icons.file_open_outlined),
            ),
            const SettingsRow(
              title: '导出诊断日志',
              subtitle: '不包含明文、密钥、token、密码或邮件正文',
              leading: Icon(Icons.bug_report_outlined),
            ),
          ],
        ),
        Text(
          MailTransportService()
              .checkAccountConfiguration(
                accounts.isEmpty
                    ? const EmailAccount(
                        id: '',
                        userId: '',
                        displayName: '',
                        emailAddress: '',
                        providerId: 'custom',
                        role: EmailAccountRole.sendAndReceive,
                        smtpHost: '',
                        smtpPort: 587,
                        smtpSecure: false,
                        imapHost: '',
                        imapPort: 993,
                        imapSecure: true,
                        authType: EmailAuthType.appPassword,
                        credentialRef: '',
                        enabled: false,
                        createdAt: 0,
                        updatedAt: 0,
                      )
                    : accounts.first,
                hasCredential: false,
              )
              .message,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  String _receiptLabel(MailReceiptMode mode) {
    return switch (mode) {
      MailReceiptMode.off => '关闭',
      MailReceiptMode.manual => '手动发送',
      MailReceiptMode.automatic => '自动发送',
    };
  }

  String _crossCheckLabel(MailKeyCrossCheckMode mode) {
    return switch (mode) {
      MailKeyCrossCheckMode.off => '关闭',
      MailKeyCrossCheckMode.standard => '标准',
      MailKeyCrossCheckMode.strict => '严格',
    };
  }

  String _crossCheckDescription(MailKeyCrossCheckMode mode) {
    return switch (mode) {
      MailKeyCrossCheckMode.off => '只发送加密密钥包。',
      MailKeyCrossCheckMode.standard => '主邮箱发送密钥包，其他发件邮箱发送 hash 校验包。',
      MailKeyCrossCheckMode.strict => '至少两个其他发件邮箱完成校验前不得使用密钥。',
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
