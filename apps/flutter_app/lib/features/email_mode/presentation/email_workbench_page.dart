import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../contacts/data/contact_repository.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/mail_package_import_store.dart';

class EmailWorkbenchPage extends ConsumerStatefulWidget {
  const EmailWorkbenchPage({super.key});

  @override
  ConsumerState<EmailWorkbenchPage> createState() => _EmailWorkbenchPageState();
}

class _EmailWorkbenchPageState extends ConsumerState<EmailWorkbenchPage> {
  final _commandController = TextEditingController();
  final _localDrafts = <_EmailDraftMessage>[];
  _EmailTarget? _selectedTarget;

  @override
  void dispose() {
    _commandController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final accounts = ref.watch(emailAccountsProvider);
    final recipients = ref.watch(emailRecipientsProvider);
    final contacts = ref.watch(contactsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: Text(
          _selectedTarget == null ? '邮箱' : _selectedTarget!.title,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        leading: _selectedTarget == null
            ? null
            : IconButton(
                tooltip: '返回邮箱列表',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedTarget = null),
              ),
        actions: [
          IconButton(
            tooltip: '导入加密包',
            icon: const Icon(Icons.input_outlined),
            onPressed: () => context.push('/email-mode/import'),
          ),
          IconButton(
            tooltip: '邮箱设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/email-mode'),
          ),
        ],
      ),
      body: _selectedTarget == null
          ? _EmailTargetList(
              userId: userId,
              accounts: accounts,
              recipients: recipients,
              contacts: contacts,
              onAddRecipient: _addRecipient,
              onShowAccounts: _showAccounts,
              onSelectTarget: (target) {
                setState(() => _selectedTarget = target);
              },
            )
          : _EmailThreadView(
              userId: userId,
              target: _selectedTarget!,
              drafts: _localDrafts
                  .where((draft) => draft.targetId == _selectedTarget!.id)
                  .toList(growable: false),
              controller: _commandController,
              onSubmit: _sendDraftToSelectedTarget,
              onChangeTargetEmail: _chooseTargetEmail,
            ),
    );
  }

  Future<void> _sendDraftToSelectedTarget() async {
    final target = _selectedTarget;
    if (target == null) return;
    final text = _commandController.text.trim();
    if (text.isEmpty) return;
    final email = target.emailAddress?.trim().isNotEmpty == true
        ? target.emailAddress!.trim()
        : await _promptCustomEmail(initialRemark: target.title);
    if (email == null || email.isEmpty) return;

    _commandController.clear();
    setState(() {
      _selectedTarget = target.copyWith(emailAddress: email);
      _localDrafts.add(
        _EmailDraftMessage(
          targetId: target.id,
          targetEmail: email,
          text: text,
          createdAt: DateTime.now(),
        ),
      );
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已生成发往 $email 的邮箱模式发送任务')),
    );
  }

  Future<void> _chooseTargetEmail() async {
    final target = _selectedTarget;
    if (target == null) return;
    final email = await _promptCustomEmail(initialRemark: target.title);
    if (email == null || email.isEmpty) return;
    setState(() {
      _selectedTarget = target.copyWith(emailAddress: email);
    });
  }

  Future<void> _addRecipient() async {
    final email = await _promptCustomEmail();
    if (email == null) return;
    ref.invalidate(emailRecipientsProvider);
  }

  Future<String?> _promptCustomEmail({String? initialRemark}) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return null;
    final emailController = TextEditingController();
    final remarkController = TextEditingController(text: initialRemark ?? '');
    final result = await showModalBottomSheet<EmailRecipient>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailController,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: '自定义收件人邮箱',
                    prefixIcon: Icon(Icons.alternate_email_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: remarkController,
                  decoration: const InputDecoration(
                    labelText: '备注',
                    prefixIcon: Icon(Icons.edit_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      final email = emailController.text.trim();
                      if (!_looksLikeEmail(email)) return;
                      final now = DateTime.now().millisecondsSinceEpoch;
                      Navigator.of(context).pop(
                        EmailRecipient(
                          id: _newId('mail_rcpt'),
                          userId: userId,
                          emailAddress: email,
                          remark: remarkController.text.trim(),
                          createdAt: now,
                          updatedAt: now,
                          lastUsedAt: now,
                        ),
                      );
                    },
                    icon: const Icon(Icons.check),
                    label: const Text('保存并使用'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    emailController.dispose();
    remarkController.dispose();
    if (result == null) return null;
    await ref.read(emailModeRepositoryProvider).saveRecipient(result);
    ref.invalidate(emailRecipientsProvider);
    return result.emailAddress;
  }

  Future<void> _showAccounts(List<EmailAccount> accounts) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('添加邮箱账号'),
              subtitle: const Text('配置 SMTP/IMAP、角色和凭据引用'),
              onTap: () {
                Navigator.of(context).pop();
                context.push('/email-mode/accounts/new');
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('邮箱模式设置'),
              subtitle: const Text('安全收据、交叉验证、隐私增强'),
              onTap: () {
                Navigator.of(context).pop();
                context.push('/email-mode');
              },
            ),
            const Divider(height: 1),
            if (accounts.isEmpty)
              const ListTile(
                leading: Icon(Icons.mark_email_unread_outlined),
                title: Text('暂无邮箱账号'),
                subtitle: Text('请先添加至少一个可发件邮箱账号'),
              )
            else
              for (final account in accounts)
                ListTile(
                  leading: const Icon(Icons.alternate_email_outlined),
                  title: Text(account.emailAddress),
                  subtitle: Text(
                    '${account.role.label} / ${account.healthStatus.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
        ),
      ),
    );
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(12, (_) => random.nextInt(256));
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${prefix}_$hex';
  }
}

class _EmailTargetList extends StatelessWidget {
  const _EmailTargetList({
    required this.userId,
    required this.accounts,
    required this.recipients,
    required this.contacts,
    required this.onAddRecipient,
    required this.onShowAccounts,
    required this.onSelectTarget,
  });

  final String? userId;
  final AsyncValue<List<EmailAccount>> accounts;
  final AsyncValue<List<EmailRecipient>> recipients;
  final AsyncValue<List<ContactEntry>> contacts;
  final VoidCallback onAddRecipient;
  final ValueChanged<List<EmailAccount>> onShowAccounts;
  final ValueChanged<_EmailTarget> onSelectTarget;

  @override
  Widget build(BuildContext context) {
    final accountItems = accounts.valueOrNull ?? const <EmailAccount>[];
    final recipientItems = recipients.valueOrNull ?? const <EmailRecipient>[];
    final contactItems = contacts.valueOrNull ?? const <ContactEntry>[];
    final sendAccounts = accountItems.where((item) => item.role.canSend).length;
    final targets = <_EmailTarget>[
      for (final recipient in recipientItems)
        _EmailTarget.fromRecipient(recipient),
      for (final contact in contactItems) _EmailTarget.fromContact(contact),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      children: [
        _EmailQuickActions(
          accountCount: accountItems.length,
          sendAccountCount: sendAccounts,
          recipientCount: recipientItems.length,
          onAccounts: () => onShowAccounts(accountItems),
          onAddRecipient: onAddRecipient,
          onImport: () => context.push('/email-mode/import'),
          onSettings: () => context.push('/email-mode'),
        ),
        const SizedBox(height: 12),
        if (accounts.isLoading || recipients.isLoading || contacts.isLoading)
          const _LoadingGroup(title: '邮箱对象')
        else if (accounts.hasError || recipients.hasError || contacts.hasError)
          _ErrorGroup(
            title: '邮箱对象加载失败',
            message: [
              if (accounts.hasError) accounts.error.toString(),
              if (recipients.hasError) recipients.error.toString(),
              if (contacts.hasError) contacts.error.toString(),
            ].join('\n'),
          )
        else
          SettingsGroup(
            title: '邮箱聊天对象',
            children: [
              if (targets.isEmpty)
                SettingsRow(
                  title: '暂无可选对象',
                  subtitle: '添加自定义邮箱，或先在联系人页保存联系人',
                  leading: const Icon(Icons.forum_outlined),
                  onTap: onAddRecipient,
                )
              else
                for (final target in targets)
                  _EmailTargetTile(
                    target: target,
                    sendAccountCount: sendAccounts,
                    onTap: () => onSelectTarget(target),
                  ),
            ],
          ),
        _RecentTaskGroup(userId: userId),
      ],
    );
  }
}

class _EmailQuickActions extends StatelessWidget {
  const _EmailQuickActions({
    required this.accountCount,
    required this.sendAccountCount,
    required this.recipientCount,
    required this.onAccounts,
    required this.onAddRecipient,
    required this.onImport,
    required this.onSettings,
  });

  final int accountCount;
  final int sendAccountCount;
  final int recipientCount;
  final VoidCallback onAccounts;
  final VoidCallback onAddRecipient;
  final VoidCallback onImport;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.45,
      children: [
        _QuickActionCard(
          icon: Icons.mark_email_read_outlined,
          title: '邮箱账号',
          subtitle: '$accountCount 个账号 / $sendAccountCount 个可发件',
          onTap: onAccounts,
        ),
        _QuickActionCard(
          icon: Icons.alternate_email_outlined,
          title: '自定义邮箱',
          subtitle: '$recipientCount 个收件人',
          onTap: onAddRecipient,
        ),
        _QuickActionCard(
          icon: Icons.input_outlined,
          title: '导入加密包',
          subtitle: '粘贴或导入 .e2eepkg',
          onTap: onImport,
        ),
        _QuickActionCard(
          icon: Icons.tune_outlined,
          title: '模式设置',
          subtitle: '收据、验证、隐私',
          onTap: onSettings,
        ),
      ],
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailTargetTile extends StatelessWidget {
  const _EmailTargetTile({
    required this.target,
    required this.sendAccountCount,
    required this.onTap,
  });

  final _EmailTarget target;
  final int sendAccountCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatarText = target.title.trim().isEmpty ? '?' : target.title[0];
    final canSend = sendAccountCount > 0;
    return ListTile(
      minTileHeight: 72,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: target.icon == null
            ? Text(
                avatarText,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              )
            : Icon(
                target.icon,
                color: theme.colorScheme.onPrimaryContainer,
              ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              target.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            canSend ? Icons.check_circle_outline : Icons.warning_amber_outlined,
            size: 18,
            color:
                canSend ? theme.colorScheme.primary : theme.colorScheme.error,
          ),
        ],
      ),
      subtitle: Text(
        target.subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _EmailThreadView extends StatelessWidget {
  const _EmailThreadView({
    required this.userId,
    required this.target,
    required this.drafts,
    required this.controller,
    required this.onSubmit,
    required this.onChangeTargetEmail,
  });

  final String? userId;
  final _EmailTarget target;
  final List<_EmailDraftMessage> drafts;
  final TextEditingController controller;
  final Future<void> Function() onSubmit;
  final Future<void> Function() onChangeTargetEmail;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _EmailThreadHeader(
          target: target,
          onChangeTargetEmail: onChangeTargetEmail,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            children: [
              if (drafts.isEmpty)
                _EmptyThreadHint(target: target)
              else
                for (final draft in drafts)
                  Align(
                    alignment: Alignment.centerRight,
                    child: _EmailDraftBubble(draft: draft),
                  ),
              _RecentTaskGroup(userId: userId),
            ],
          ),
        ),
        _EmailCommandInput(
          controller: controller,
          target: target,
          onSubmit: onSubmit,
        ),
      ],
    );
  }
}

class _EmailThreadHeader extends StatelessWidget {
  const _EmailThreadHeader({
    required this.target,
    required this.onChangeTargetEmail,
  });

  final _EmailTarget target;
  final Future<void> Function() onChangeTargetEmail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6),
          ),
        ),
      ),
      child: ListTile(
        leading: const Icon(Icons.outgoing_mail),
        title: Text(target.emailAddress ?? '未选择收件邮箱'),
        subtitle: Text(target.sourceLabel),
        trailing: TextButton(
          onPressed: onChangeTargetEmail,
          child: Text(target.emailAddress == null ? '填写邮箱' : '切换'),
        ),
      ),
    );
  }
}

class _EmptyThreadHint extends StatelessWidget {
  const _EmptyThreadHint({required this.target});

  final _EmailTarget target;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(
            Icons.mail_lock_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            '给 ${target.title} 发送邮箱模式加密包',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            '邮箱只搬运不可读包；会话名、附件名、消息序号不会写入邮件主题或外层包。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _EmailDraftBubble extends StatelessWidget {
  const _EmailDraftBubble({required this.draft});

  final _EmailDraftMessage draft;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            draft.text,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '待发送到 ${draft.targetEmail}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
          ),
        ],
      ),
    );
  }
}

class _RecentTaskGroup extends StatelessWidget {
  const _RecentTaskGroup({required this.userId});

  final String? userId;

  @override
  Widget build(BuildContext context) {
    if (userId == null) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<List<MailPackageImportRecord>>(
      future: MailPackageImportStore().readRecords(userId!),
      builder: (context, snapshot) {
        final records = snapshot.data ?? const <MailPackageImportRecord>[];
        return SettingsGroup(
          title: '最近邮件任务',
          children: [
            if (records.isEmpty)
              const SettingsRow(
                title: '暂无邮件任务',
                subtitle: '粘贴导入或生成邮箱加密包后会显示在这里',
                leading: Icon(Icons.inbox_outlined),
              )
            else
              for (final record in records.reversed.take(5))
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(_statusText(record.status)),
                  subtitle: Text(
                    record.note?.isNotEmpty == true
                        ? record.note!
                        : record.packageId,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
        );
      },
    );
  }

  static String _statusText(MailPackageImportStatus status) {
    return switch (status) {
      MailPackageImportStatus.accepted => '已验证',
      MailPackageImportStatus.pendingVerification => '待验证',
      MailPackageImportStatus.duplicatePackage => '重复导入',
      MailPackageImportStatus.duplicateInnerPackage => '重复内层包',
      MailPackageImportStatus.duplicateMessageSeq => '重复序号',
      MailPackageImportStatus.missingPackage => '发现缺包',
      MailPackageImportStatus.hashChainMismatch => '验证失败',
      MailPackageImportStatus.rejected => '已拒绝',
    };
  }
}

class _EmailCommandInput extends StatelessWidget {
  const _EmailCommandInput({
    required this.controller,
    required this.target,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final _EmailTarget target;
  final Future<void> Function() onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6),
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        10,
        12,
        10 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '复制加密包',
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: controller.text.trim()),
              );
            },
            icon: const Icon(Icons.copy_outlined),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: target.emailAddress == null
                    ? '输入内容，发送前会要求填写收件邮箱'
                    : '写给 ${target.title}',
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: '发送',
            onPressed: () => onSubmit(),
            icon: const Icon(Icons.send_outlined),
          ),
        ],
      ),
    );
  }
}

class _LoadingGroup extends StatelessWidget {
  const _LoadingGroup({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: title,
          subtitle: '加载中',
          leading: const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ],
    );
  }
}

class _ErrorGroup extends StatelessWidget {
  const _ErrorGroup({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: title,
          subtitle: message,
          leading: const Icon(Icons.error_outline),
        ),
      ],
    );
  }
}

class _EmailTarget {
  const _EmailTarget({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.sourceLabel,
    this.emailAddress,
    this.icon,
  });

  factory _EmailTarget.fromRecipient(EmailRecipient recipient) {
    return _EmailTarget(
      id: 'recipient:${recipient.id}',
      title: recipient.title,
      subtitle: recipient.emailAddress,
      sourceLabel: '自定义邮箱收件人',
      emailAddress: recipient.emailAddress,
      icon: Icons.alternate_email_outlined,
    );
  }

  factory _EmailTarget.fromContact(ContactEntry contact) {
    return _EmailTarget(
      id: 'contact:${contact.id}',
      title: contact.title,
      subtitle: contact.effectiveEmail ?? contact.summaryText,
      sourceLabel: '联系人资料',
      emailAddress: contact.effectiveEmail,
    );
  }

  final String id;
  final String title;
  final String subtitle;
  final String sourceLabel;
  final String? emailAddress;
  final IconData? icon;

  _EmailTarget copyWith({String? emailAddress}) {
    return _EmailTarget(
      id: id,
      title: title,
      subtitle: subtitle,
      sourceLabel: sourceLabel,
      emailAddress: emailAddress ?? this.emailAddress,
      icon: icon,
    );
  }
}

class _EmailDraftMessage {
  const _EmailDraftMessage({
    required this.targetId,
    required this.targetEmail,
    required this.text,
    required this.createdAt,
  });

  final String targetId;
  final String targetEmail;
  final String text;
  final DateTime createdAt;
}

bool _looksLikeEmail(String value) {
  final trimmed = value.trim();
  return trimmed.contains('@') && trimmed.contains('.');
}
