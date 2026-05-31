import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../contacts/data/contact_repository.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../keys/data/device_key_repository.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_outbox_repository.dart';
import '../data/mail_inner_payload_models.dart';
import '../data/mail_package_codec.dart';
import '../data/mail_package_security_service.dart';
import '../data/mail_payload_crypto_service.dart';

class EmailWorkbenchPage extends ConsumerStatefulWidget {
  const EmailWorkbenchPage({super.key});

  @override
  ConsumerState<EmailWorkbenchPage> createState() => _EmailWorkbenchPageState();
}

class _EmailWorkbenchPageState extends ConsumerState<EmailWorkbenchPage> {
  final _commandController = TextEditingController();
  _EmailTarget? _selectedTarget;

  @override
  void dispose() {
    _commandController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    if (userId == null) return const SizedBox.shrink();

    final emailModeEnabled = ref.watch(emailModeEnabledProvider(userId));
    return emailModeEnabled.when(
      data: (enabled) {
        if (!enabled) return const _EmailModeDisabledView();
        return _buildWorkbench(context);
      },
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        body: Center(child: Text('邮箱模式状态读取失败：$error')),
      ),
    );
  }

  Widget _buildWorkbench(BuildContext context) {
    final accounts = ref.watch(emailAccountsProvider);
    final recipients = ref.watch(emailRecipientsProvider);
    final contacts = ref.watch(contactsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        centerTitle: false,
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
              accounts: accounts,
              recipients: recipients,
              contacts: contacts,
              onAddRecipient: _addRecipient,
              onSelectTarget: (target) {
                setState(() => _selectedTarget = target);
              },
            )
          : _EmailThreadView(
              target: _selectedTarget!,
              controller: _commandController,
              onSubmit: _sendToSelectedTarget,
              onCopyLatestTask: _copyLatestTask,
              onDeleteTask: _deleteTask,
            ),
    );
  }

  Future<void> _sendToSelectedTarget() async {
    final user = ref.read(sessionControllerProvider).user;
    final userId = user?.id;
    final target = _selectedTarget;
    if (userId == null || target == null) return;
    final text = _commandController.text.trim();
    if (text.isEmpty) return;

    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    if (material == null) {
      _showSnack('请先生成本机身份密钥后再生成邮箱包。');
      return;
    }

    final accounts = await ref.read(emailAccountsProvider.future);
    final sendAccounts = accounts
        .where((account) => account.enabled && account.role.canSend)
        .toList(growable: false);
    if (sendAccounts.isEmpty) {
      _showSnack('没有可用发件账号，请先在邮箱设置中添加账号。');
      return;
    }

    final toEmail = await _resolveTargetEmail(target);
    if (toEmail == null || toEmail.trim().isEmpty) return;

    final fromAccount = sendAccounts.firstWhere(
      (account) => account.isDefaultSender,
      orElse: () => sendAccounts.first,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final messageId = _newId('mail_msg');
    final innerPackageId = _newId('inner_pkg');
    final conversationId = target.targetId;
    final senderDeviceId = material.record.serverDeviceId?.isNotEmpty == true
        ? material.record.serverDeviceId!
        : material.record.keyId;
    final innerPayload = MailMessageInnerPayload(
      conversationId: conversationId,
      conversationEpoch: 0,
      messageSeq: now,
      previousEnvelopeHash: '',
      senderUserId: userId,
      senderDeviceId: senderDeviceId,
      recipientUserIds: [target.targetId],
      keyVersion: 0,
      message: {
        'kind': 'text',
        'messageId': messageId,
        'body': text,
        'attachments': const <Object?>[],
      },
      receiptPolicy: const {
        'requestReceipt': false,
        'receiptMode': 'off',
      },
      antiReplay: {
        'innerPackageId': innerPackageId,
        'createdAt': now,
        'expiresAt': now + const Duration(days: 7).inMilliseconds,
      },
    );

    final codec = MailPackageCodec();
    final payloadJson = codec.canonicalJson(innerPayload.toJson());
    final crypto = MailPayloadCryptoService();
    final encryptedPayload = await crypto.encryptLocalDev(
      userId: userId,
      cleartext: payloadJson,
    );
    final security = MailPackageSecurityService(codec: codec);
    final packageId = security.newPackageId();
    final createdAtBucket = security.createdAtBucket(now);
    final envelope = await security.signEnvelope(
      material: material,
      packageId: packageId,
      routingHint: security.routingHint(
        routingSecret: 'local-dev-only:$userId',
        conversationId: conversationId,
        epochBucket: createdAtBucket,
      ),
      keyHint: security.keyHint(
        conversationSecret: 'local-dev-only:$userId:$conversationId',
        keyVersion: 0,
      ),
      createdAtBucket: createdAtBucket,
      payloadCiphertext: encryptedPayload.payloadCiphertext,
      payloadNonce: encryptedPayload.payloadNonce,
      cipherSuite: MailPayloadCryptoService.localDevCipherSuite,
    );
    final task = EmailOutboxTask(
      id: _newId('mail_task'),
      userId: userId,
      targetType: target.kind == _EmailTargetKind.contact
          ? EmailOutboxTargetType.contact
          : EmailOutboxTargetType.customRecipient,
      targetId: target.targetId,
      toEmail: toEmail,
      fromAccountId: fromAccount.id,
      packageId: packageId,
      mailBody: codec.buildMailBody(envelope),
      status: EmailOutboxTaskStatus.ready,
      error: '已生成本地加密包，等待 SMTP 接入。${MailPayloadCryptoService.localDevWarning}',
      createdAt: now,
      updatedAt: now,
      isPlaceholderPackage: false,
      innerPayloadType: innerPayload.type.name,
      conversationId: conversationId,
      plaintextPreviewLocalOnly: _preview(text),
    );
    await ref.read(emailOutboxRepositoryProvider).saveTask(task);
    ref.invalidate(emailOutboxTasksProvider);
    ref.invalidate(emailOutboxTasksForTargetProvider(target.targetId));
    _commandController.clear();
    setState(() {
      _selectedTarget = target.copyWith(emailAddress: toEmail);
    });
    _showSnack('已生成本地加密包：等待 SMTP 接入。');
  }

  Future<void> _copyLatestTask(_EmailTarget target) async {
    final tasks = await ref
        .read(emailOutboxTasksForTargetProvider(target.targetId).future);
    if (tasks.isEmpty) {
      _showSnack('暂无可复制的邮件包。');
      return;
    }
    await Clipboard.setData(ClipboardData(text: tasks.first.mailBody));
    _showSnack('已复制最近邮件包。');
  }

  Future<void> _deleteTask(EmailOutboxTask task) async {
    await ref.read(emailOutboxRepositoryProvider).deleteTask(
          task.userId,
          task.id,
        );
    ref.invalidate(emailOutboxTasksProvider);
    ref.invalidate(emailOutboxTasksForTargetProvider(task.targetId));
    _showSnack('已删除邮件任务。');
  }

  Future<String?> _resolveTargetEmail(_EmailTarget target) async {
    if (target.kind == _EmailTargetKind.customRecipient) {
      return target.emailAddress;
    }
    final emails =
        await ref.read(contactEmailAddressesProvider(target.targetId).future);
    final sendable = emails
        .where((email) =>
            !email.disabled &&
            email.canSendToThisAddress &&
            email.email.trim().isNotEmpty)
        .toList(growable: false);
    if (sendable.isEmpty) {
      _showSnack('该联系人没有可发送邮箱，请先在联系人邮箱资料中添加。');
      return null;
    }
    final defaults =
        sendable.where((email) => email.isDefaultSendTarget).toList();
    if (defaults.length == 1) return defaults.single.email;
    if (sendable.length == 1) return sendable.single.email;
    if (!mounted) return null;
    final selected = await showModalBottomSheet<ContactEmailAddress>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('选择发送目标邮箱'),
              subtitle: Text('联系人有多个可发送邮箱，发送前需要确认。'),
            ),
            for (final email in sendable)
              ListTile(
                leading: Icon(
                  email.verified
                      ? Icons.verified_outlined
                      : Icons.warning_amber_outlined,
                ),
                title: Text(email.email),
                subtitle: Text([
                  if (email.remark.trim().isNotEmpty) email.remark,
                  if (email.isDefaultSendTarget) '默认发送目标',
                  email.verified ? '已验证' : '未验证',
                ].join(' / ')),
                onTap: () => Navigator.of(context).pop(email),
              ),
          ],
        ),
      ),
    );
    return selected?.email;
  }

  Future<void> _addRecipient() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final emailController = TextEditingController();
    final remarkController = TextEditingController();
    final result = await showModalBottomSheet<EmailRecipient>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
          child: Column(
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
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final email = emailController.text.trim();
                  if (email.isEmpty || !email.contains('@')) return;
                  final now = DateTime.now().millisecondsSinceEpoch;
                  Navigator.of(context).pop(
                    EmailRecipient(
                      id: _newId('mail_recipient'),
                      userId: userId,
                      emailAddress: email,
                      remark: remarkController.text.trim(),
                      createdAt: now,
                      updatedAt: now,
                    ),
                  );
                },
                child: const Text('保存收件人'),
              ),
            ],
          ),
        );
      },
    );
    emailController.dispose();
    remarkController.dispose();
    if (result == null) return;
    await ref.read(emailModeRepositoryProvider).saveRecipient(result);
    ref.invalidate(emailRecipientsProvider);
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${prefix}_$hex';
  }

  String _preview(String text) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= 80) return compact;
    return '${compact.substring(0, 80)}...';
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _EmailModeDisabledView extends StatelessWidget {
  const _EmailModeDisabledView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('邮箱')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.alternate_email_outlined, size: 48),
              const SizedBox(height: 16),
              Text('邮箱模式未启用', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('请先在邮箱模式设置中开启后再使用邮箱工作台。'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/chats'),
                child: const Text('返回聊天'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailTargetList extends ConsumerWidget {
  const _EmailTargetList({
    required this.accounts,
    required this.recipients,
    required this.contacts,
    required this.onAddRecipient,
    required this.onSelectTarget,
  });

  final AsyncValue<List<EmailAccount>> accounts;
  final AsyncValue<List<EmailRecipient>> recipients;
  final AsyncValue<List<ContactEntry>> contacts;
  final VoidCallback onAddRecipient;
  final ValueChanged<_EmailTarget> onSelectTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        _EmailStatusHeader(accounts: accounts),
        const SizedBox(height: 12),
        SettingsGroup(
          title: '联系人',
          children: contacts.when(
            data: (items) {
              if (items.isEmpty) {
                return const [
                  SettingsRow(
                    title: '暂无联系人',
                    subtitle: '添加联系人后，可在这里选择邮箱发送对象。',
                    leading: Icon(Icons.contacts_outlined),
                  ),
                ];
              }
              return [
                for (final contact in items)
                  _ContactEmailTargetTile(
                    contact: contact,
                    onTap: onSelectTarget,
                  ),
              ];
            },
            loading: () => const [
              ListTile(title: Text('正在加载联系人...')),
            ],
            error: (error, _) => [
              ListTile(title: Text('联系人加载失败：$error')),
            ],
          ),
        ),
        SettingsGroup(
          title: '自定义邮箱',
          children: [
            SettingsRow(
              title: '添加自定义收件人',
              subtitle: '用于临时邮箱对象，不会和联系人邮箱混在一起。',
              leading: const Icon(Icons.add_circle_outline),
              onTap: onAddRecipient,
            ),
            ...recipients.when(
              data: (items) {
                if (items.isEmpty) {
                  return const [
                    SettingsRow(
                      title: '暂无自定义收件人',
                      subtitle: '可以直接添加一个邮箱地址生成邮件包。',
                      leading: Icon(Icons.alternate_email_outlined),
                    ),
                  ];
                }
                return [
                  for (final recipient in items)
                    _CustomEmailTargetTile(
                      recipient: recipient,
                      onTap: onSelectTarget,
                    ),
                ];
              },
              loading: () => const [
                ListTile(title: Text('正在加载自定义邮箱...')),
              ],
              error: (error, _) => [
                ListTile(title: Text('自定义邮箱加载失败：$error')),
              ],
            ),
          ],
        ),
        const _RecentOutboxGroup(),
      ],
    );
  }
}

class _EmailStatusHeader extends StatelessWidget {
  const _EmailStatusHeader({required this.accounts});

  final AsyncValue<List<EmailAccount>> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: accounts.when(
          data: (items) {
            final enabled = items.where((account) => account.enabled).toList();
            final sendCount =
                enabled.where((account) => account.role.canSend).length;
            final receiveCount =
                enabled.where((account) => account.role.canReceive).length;
            return Row(
              children: [
                const Icon(Icons.alternate_email_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('邮箱模式状态', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '${items.length} 个账号，$sendCount 个可发件，$receiveCount 个可收件',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
          loading: () => const Text('正在读取邮箱账号状态...'),
          error: (error, _) => Text('邮箱账号状态读取失败：$error'),
        ),
      ),
    );
  }
}

class _ContactEmailTargetTile extends ConsumerWidget {
  const _ContactEmailTargetTile({
    required this.contact,
    required this.onTap,
  });

  final ContactEntry contact;
  final ValueChanged<_EmailTarget> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emails = ref.watch(contactEmailAddressesProvider(contact.id));
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(contact.id));
    return emails.when(
      data: (items) {
        final active = items.where((item) => !item.disabled).toList();
        final sendable =
            active.where((item) => item.canSendToThisAddress).toList();
        ContactEmailAddress? defaultEmail;
        for (final item in sendable) {
          if (item.isDefaultSendTarget) {
            defaultEmail = item;
            break;
          }
        }
        defaultEmail ??= sendable.isNotEmpty ? sendable.first : null;
        final latest = tasks.valueOrNull?.isEmpty == false
            ? tasks.valueOrNull!.first
            : null;
        return ListTile(
          leading: CircleAvatar(child: Text(_avatarText(contact.title))),
          title: Text(contact.title),
          subtitle: Text(
            [
              '${active.length} 个绑定邮箱',
              defaultEmail?.email ?? '未设置默认邮箱',
              latest == null ? '暂无邮件任务' : '最近任务：${latest.status.label}',
            ].join(' / '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => onTap(
            _EmailTarget.contact(
              targetId: contact.id,
              title: contact.title,
              emailAddress: defaultEmail?.email,
            ),
          ),
        );
      },
      loading: () => ListTile(
        leading: CircleAvatar(child: Text(_avatarText(contact.title))),
        title: Text(contact.title),
        subtitle: const Text('正在读取联系人邮箱...'),
      ),
      error: (error, _) => ListTile(
        leading: CircleAvatar(child: Text(_avatarText(contact.title))),
        title: Text(contact.title),
        subtitle: Text('联系人邮箱读取失败：$error'),
      ),
    );
  }
}

class _CustomEmailTargetTile extends ConsumerWidget {
  const _CustomEmailTargetTile({
    required this.recipient,
    required this.onTap,
  });

  final EmailRecipient recipient;
  final ValueChanged<_EmailTarget> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(recipient.id));
    final latest =
        tasks.valueOrNull?.isEmpty == false ? tasks.valueOrNull!.first : null;
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.alternate_email_outlined)),
      title: Text(recipient.title),
      subtitle: Text(
        [
          recipient.emailAddress,
          latest == null ? '暂无邮件任务' : '最近任务：${latest.status.label}',
        ].join(' / '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => onTap(
        _EmailTarget.customRecipient(
          targetId: recipient.id,
          title: recipient.title,
          emailAddress: recipient.emailAddress,
        ),
      ),
    );
  }
}

class _RecentOutboxGroup extends ConsumerWidget {
  const _RecentOutboxGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(emailOutboxTasksProvider);
    return SettingsGroup(
      title: '最近邮件任务',
      children: tasks.when(
        data: (items) {
          if (items.isEmpty) {
            return const [
              SettingsRow(
                title: '暂无任务',
                subtitle: '在对象页输入内容后会生成本地加密包任务。',
                leading: Icon(Icons.outbox_outlined),
              ),
            ];
          }
          return [
            for (final task in items.take(5))
              ListTile(
                leading: const Icon(Icons.outbox_outlined),
                title: Text(task.toEmail),
                subtitle: Text(
                  [
                    task.isPlaceholderPackage ? '占位包/演示包' : '本地加密包',
                    task.status.label,
                    task.error ?? '',
                  ].where((line) => line.isNotEmpty).join(' / '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ];
        },
        loading: () => const [ListTile(title: Text('正在加载邮件任务...'))],
        error: (error, _) => [ListTile(title: Text('邮件任务加载失败：$error'))],
      ),
    );
  }
}

class _EmailThreadView extends ConsumerWidget {
  const _EmailThreadView({
    required this.target,
    required this.controller,
    required this.onSubmit,
    required this.onCopyLatestTask,
    required this.onDeleteTask,
  });

  final _EmailTarget target;
  final TextEditingController controller;
  final VoidCallback onSubmit;
  final ValueChanged<_EmailTarget> onCopyLatestTask;
  final ValueChanged<EmailOutboxTask> onDeleteTask;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(emailOutboxTasksForTargetProvider(target.targetId));
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(
                    target.kind == _EmailTargetKind.contact
                        ? Icons.person_outline
                        : Icons.alternate_email_outlined,
                  ),
                  title: Text(target.title),
                  subtitle: Text(target.emailAddress ?? '发送前将选择目标邮箱'),
                ),
              ),
              const SizedBox(height: 12),
              const Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('当前生成本地可解密邮件包'),
                  subtitle: Text(MailPayloadCryptoService.localDevWarning),
                ),
              ),
              const SizedBox(height: 12),
              ...tasks.when(
                data: (items) {
                  if (items.isEmpty) {
                    return const [
                      Card(
                        elevation: 0,
                        child: ListTile(
                          leading: Icon(Icons.outbox_outlined),
                          title: Text('暂无邮件任务'),
                          subtitle: Text('在底部输入内容后，会生成待发送本地加密包。'),
                        ),
                      ),
                    ];
                  }
                  return [
                    for (final task in items)
                      Card(
                        elevation: 0,
                        child: ListTile(
                          leading: const Icon(Icons.outbox_outlined),
                          title: Text(
                            task.isPlaceholderPackage
                                ? '占位包/演示包：${task.status.label}'
                                : '本地加密包：${task.status.label}',
                          ),
                          subtitle: Text(
                            [
                              '收件：${task.toEmail}',
                              'packageId: ${task.packageId}',
                              if (task.plaintextPreviewLocalOnly != null)
                                '本地预览：${task.plaintextPreviewLocalOnly}',
                              task.error ?? '',
                            ].where((line) => line.isNotEmpty).join('\n'),
                          ),
                          isThreeLine: true,
                          trailing: task.status == EmailOutboxTaskStatus.ready
                              ? IconButton(
                                  tooltip: '删除任务',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => onDeleteTask(task),
                                )
                              : null,
                        ),
                      ),
                  ];
                },
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (error, _) => [
                  Card(
                    elevation: 0,
                    child: ListTile(title: Text('任务加载失败：$error')),
                  ),
                ],
              ),
            ],
          ),
        ),
        _EmailCommandInput(
          controller: controller,
          onSubmit: onSubmit,
          onCopyLatest: () => onCopyLatestTask(target),
        ),
      ],
    );
  }
}

class _EmailCommandInput extends StatelessWidget {
  const _EmailCommandInput({
    required this.controller,
    required this.onSubmit,
    required this.onCopyLatest,
  });

  final TextEditingController controller;
  final VoidCallback onSubmit;
  final VoidCallback onCopyLatest;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + bottom),
        child: Row(
          children: [
            IconButton(
              tooltip: '复制最近邮件包',
              icon: const Icon(Icons.copy_outlined),
              onPressed: onCopyLatest,
            ),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '输入内容后生成本地加密包',
                  helperText: '使用 local-dev-only 开发密钥，不能用于真实安全通信',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: '生成本地加密包',
              icon: const Icon(Icons.send_outlined),
              onPressed: onSubmit,
            ),
          ],
        ),
      ),
    );
  }
}

enum _EmailTargetKind {
  contact,
  customRecipient,
}

class _EmailTarget {
  const _EmailTarget._({
    required this.kind,
    required this.targetId,
    required this.title,
    this.emailAddress,
  });

  factory _EmailTarget.contact({
    required String targetId,
    required String title,
    String? emailAddress,
  }) {
    return _EmailTarget._(
      kind: _EmailTargetKind.contact,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress,
    );
  }

  factory _EmailTarget.customRecipient({
    required String targetId,
    required String title,
    required String emailAddress,
  }) {
    return _EmailTarget._(
      kind: _EmailTargetKind.customRecipient,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress,
    );
  }

  final _EmailTargetKind kind;
  final String targetId;
  final String title;
  final String? emailAddress;

  _EmailTarget copyWith({String? emailAddress}) {
    return _EmailTarget._(
      kind: kind,
      targetId: targetId,
      title: title,
      emailAddress: emailAddress ?? this.emailAddress,
    );
  }
}

String _avatarText(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.characters.first.toUpperCase();
}
