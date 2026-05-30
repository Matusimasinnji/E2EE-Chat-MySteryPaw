import 'package:flutter/material.dart';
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
        title: const Text(
          '邮箱',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '邮箱设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/email-mode'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              children: [
                accounts.when(
                  data: (items) => _AccountStatusGroup(accounts: items),
                  loading: () => const _LoadingGroup(title: '邮箱账号'),
                  error: (error, _) => _ErrorGroup(
                    title: '邮箱账号',
                    message: error.toString(),
                  ),
                ),
                recipients.when(
                  data: (items) => _RecipientGroup(recipients: items),
                  loading: () => const _LoadingGroup(title: '收件人'),
                  error: (error, _) => _ErrorGroup(
                    title: '收件人',
                    message: error.toString(),
                  ),
                ),
                contacts.when(
                  data: (items) => _EmailContactsGroup(contacts: items),
                  loading: () => const _LoadingGroup(title: '邮箱联系人'),
                  error: (error, _) => _ErrorGroup(
                    title: '邮箱联系人',
                    message: error.toString(),
                  ),
                ),
                _RecentTaskGroup(userId: userId),
              ],
            ),
          ),
          _EmailCommandInput(
            controller: _commandController,
            onSubmit: () {
              final text = _commandController.text.trim();
              if (text.isEmpty) return;
              _commandController.clear();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('邮件指令已暂存，发送流程将在后续接入')),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AccountStatusGroup extends StatelessWidget {
  const _AccountStatusGroup({required this.accounts});

  final List<EmailAccount> accounts;

  @override
  Widget build(BuildContext context) {
    final sendCount = accounts.where((account) => account.role.canSend).length;
    final receiveCount =
        accounts.where((account) => account.role.canReceive).length;
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: '邮箱账号状态',
          subtitle: accounts.isEmpty
              ? '未配置邮箱账号'
              : '${accounts.length} 个账号，$sendCount 个可发件，$receiveCount 个可收件',
          leading: const Icon(Icons.mark_email_read_outlined),
          onTap: () => context.push('/email-mode'),
        ),
      ],
    );
  }
}

class _RecipientGroup extends StatelessWidget {
  const _RecipientGroup({required this.recipients});

  final List<EmailRecipient> recipients;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: '收件人 / 联系人',
          subtitle:
              recipients.isEmpty ? '未添加邮箱收件人' : '${recipients.length} 个邮箱收件人',
          leading: const Icon(Icons.alternate_email_outlined),
          onTap: () => context.push('/email-mode'),
        ),
        for (final recipient in recipients.take(3))
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.mail_outline)),
            title: Text(recipient.title),
            subtitle: Text(recipient.emailAddress),
          ),
      ],
    );
  }
}

class _EmailContactsGroup extends StatelessWidget {
  const _EmailContactsGroup({required this.contacts});

  final List<ContactEntry> contacts;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: '邮箱联系人资料',
          subtitle: contacts.isEmpty ? '暂无联系人' : '${contacts.length} 位联系人',
          leading: const Icon(Icons.contact_mail_outlined),
          onTap:
              contacts.isEmpty ? null : () => _showContacts(context, contacts),
        ),
      ],
    );
  }

  void _showContacts(BuildContext context, List<ContactEntry> contacts) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: contacts.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final contact = contacts[index];
            return ListTile(
              leading: CircleAvatar(
                child: Text(contact.title.isEmpty ? '?' : contact.title[0]),
              ),
              title: Text(contact.title),
              subtitle: Text(contact.effectiveEmail ?? contact.id),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).pop();
                context
                    .push('/email/contacts/${Uri.encodeComponent(contact.id)}');
              },
            );
          },
        ),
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
    required this.onSubmit,
  });

  final TextEditingController controller;
  final VoidCallback onSubmit;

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
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '输入邮件指令或待发送内容',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: '发送',
            onPressed: onSubmit,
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
