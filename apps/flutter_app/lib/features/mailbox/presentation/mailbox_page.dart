import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/mailbox_package.dart';
import '../data/mailbox_settings.dart';
import '../data/mailbox_transport.dart';

final mailboxInboxProvider =
    FutureProvider.family<List<MailboxMessage>, String>((ref, userId) async {
  return ref.watch(mailboxSettingsProvider).readCachedMessages(userId);
});

final mailboxFetchingProvider =
    StateProvider.family<bool, String>((ref, userId) {
  return false;
});

Future<void> _pollMailboxInbox(WidgetRef ref, String userId) async {
  final fetching = mailboxFetchingProvider(userId);
  if (ref.read(fetching)) return;
  ref.read(fetching.notifier).state = true;
  try {
    final settings = ref.read(mailboxSettingsProvider);
    final account = await settings.defaultAccount(userId);
    if (account == null) return;
    final cached = await settings.readCachedMessages(userId);
    final seen = await settings.readSeenMessageIds(userId);
    final fetched =
        await const MailboxTransport().fetchRecent(account, limit: 50);
    final nextById = <String, MailboxMessage>{
      for (final message in cached) message.id: message,
    };
    var changed = false;
    for (final message in fetched) {
      if (seen.add(message.id)) {
        nextById[message.id] = message;
        changed = true;
      }
    }
    if (changed) {
      await settings.writeSeenMessageIds(userId, seen);
      await settings.writeCachedMessages(userId, nextById.values.toList());
      ref.invalidate(mailboxInboxProvider(userId));
    }
  } finally {
    ref.read(fetching.notifier).state = false;
  }
}

class MailboxPage extends ConsumerStatefulWidget {
  const MailboxPage({super.key});

  @override
  ConsumerState<MailboxPage> createState() => _MailboxPageState();
}

class _MailboxPageState extends ConsumerState<MailboxPage> {
  static const double _connectivitySheetHeightFactor = 0.97;

  bool _sheetScheduled = false;
  _MailboxThreadSummary? _selectedThread;
  Timer? _mailboxPollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final userId = ref.read(sessionControllerProvider).user?.id;
      if (userId != null) unawaited(_pollMailboxInbox(ref, userId));
    });
    _mailboxPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final userId = ref.read(sessionControllerProvider).user?.id;
      if (userId == null) return;
      unawaited(_pollMailboxInbox(ref, userId));
    });
  }

  @override
  void dispose() {
    _mailboxPollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final accounts = userId == null
        ? const AsyncValue<List<MailboxAccount>>.data([])
        : ref.watch(mailboxAccountsProvider(userId));
    final accountItems = accounts.valueOrNull ?? const <MailboxAccount>[];
    final hasAccount = accountItems.isNotEmpty;
    final mailboxContacts = userId == null
        ? const <MailboxContact>[]
        : ref.watch(mailboxContactsProvider(userId)).valueOrNull ??
            const <MailboxContact>[];

    accounts.whenData((items) {
      if (items.isEmpty && !_sheetScheduled && userId != null) {
        _sheetScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _addAccount(userId, firstRun: true);
        });
      }
    });

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : const Color(0xFFF2F2F7);
    final foregroundColor = isDark ? Colors.white : const Color(0xFF111827);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        centerTitle: false,
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _selectedThread == null
              ? '邮箱'
              : _threadDisplayTitle(_selectedThread!, mailboxContacts),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        leading: _selectedThread == null
            ? null
            : IconButton(
                tooltip: '返回邮箱列表',
                onPressed: () => setState(() => _selectedThread = null),
                icon: const Icon(Icons.arrow_back),
              ),
        actions: [
          if (_selectedThread == null)
            IconButton(
              tooltip: '向指定邮箱发送',
              onPressed: userId == null || !hasAccount
                  ? null
                  : () => _sendToAddress(userId),
              icon: const Icon(Icons.outgoing_mail),
            ),
          if (_selectedThread == null)
            IconButton(
              tooltip: '设置',
              onPressed: userId == null ? null : () => _openSettings(userId),
              icon: const Icon(Icons.settings_outlined),
            ),
          if (_selectedThread != null)
            IconButton(
              tooltip: '聊天设置',
              onPressed: userId == null
                  ? null
                  : () => _openThreadSettings(userId, _selectedThread!),
              icon: const Icon(Icons.tune_outlined),
            ),
        ],
      ),
      body: userId == null
          ? const _MailboxEmptyView(text: '请先登录')
          : accounts.when(
              loading: () => _MailboxListView(
                userId: userId,
                accounts: accountItems,
                accountLoading: true,
                onSelect: (thread) {
                  final contact = thread.contact;
                  if (contact != null) {
                    context.push('/email/contact-chat', extra: contact);
                  }
                },
                onRefresh: () => _pollMailboxInbox(ref, userId),
              ),
              error: (error, _) => _MailboxEmptyView(text: '邮箱配置读取失败：$error'),
              data: (items) {
                if (items.isEmpty) {
                  return _MailboxListView(
                    userId: userId,
                    accounts: items,
                    accountLoading: false,
                    onSelect: (thread) {
                      final contact = thread.contact;
                      if (contact != null) {
                        context.push('/email/contact-chat', extra: contact);
                      }
                    },
                    onRefresh: () => _pollMailboxInbox(ref, userId),
                  );
                }
                if (items.isEmpty) {
                  return const _MailboxEmptyView(text: '完成邮箱配置后，这里会显示邮箱会话。');
                }
                if (_selectedThread != null) {
                  return _MailboxThreadView(
                    userId: userId,
                    account: items.first,
                    thread: _selectedThread!,
                    onSent: () => unawaited(_pollMailboxInbox(ref, userId)),
                  );
                }
                return _MailboxListView(
                  userId: userId,
                  accounts: items,
                  onSelect: (thread) {
                    final contact = thread.contact;
                    if (contact != null) {
                      context.push('/email/contact-chat', extra: contact);
                      return;
                    }
                    setState(() {
                      _selectedThread = thread;
                    });
                  },
                  onRefresh: () => _pollMailboxInbox(ref, userId),
                );
              },
            ),
    );
  }

  Future<void> _addAccount(
    String userId, {
    bool firstRun = false,
    BuildContext? sheetContext,
  }) async {
    final hostContext = sheetContext ?? context;
    final result = await showModalBottomSheet<MailboxAccount>(
      context: hostContext,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => const _MailboxConfigureSheet(),
    );
    if (result == null || !mounted || !hostContext.mounted) {
      _sheetScheduled = false;
      return;
    }

    final ok = await showModalBottomSheet<bool>(
          context: hostContext,
          useRootNavigator: true,
          isScrollControlled: true,
          enableDrag: false,
          isDismissible: false,
          showDragHandle: false,
          backgroundColor: Colors.transparent,
          builder: (context) => FractionallySizedBox(
            widthFactor: 1,
            heightFactor: _connectivitySheetHeightFactor,
            child: _MailboxConnectivitySheet(account: result),
          ),
        ) ??
        false;
    if (ok) {
      await ref.read(mailboxSettingsProvider).upsertAccount(userId, result);
      ref.invalidate(mailboxAccountsProvider(userId));
      ref.invalidate(mailboxConfiguredProvider(userId));
      ref.invalidate(mailboxAccountLabelProvider(userId));
    } else if (firstRun && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('邮箱连通性测试未通过，未保存账号')),
      );
    }
    _sheetScheduled = false;
  }

  Future<void> _openSettings(String userId) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MailboxSettingsPage(
          userId: userId,
          onAddAccount: (context) => _addAccount(
            userId,
            sheetContext: context,
          ),
        ),
      ),
    );
  }

  Future<void> _sendToAddress(String userId) async {
    final account =
        await ref.read(mailboxSettingsProvider).defaultAccount(userId);
    if (account == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => _SendToAddressSheet(
        userId: userId,
        account: account,
        onSent: () => unawaited(_pollMailboxInbox(ref, userId)),
      ),
    );
  }

  Future<void> _openThreadSettings(
    String userId,
    _MailboxThreadSummary thread,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => _MailboxThreadSettingsSheet(
        userId: userId,
        thread: thread,
      ),
    );
  }
}

class MailboxSettingsPage extends ConsumerWidget {
  const MailboxSettingsPage({
    required this.userId,
    required this.onAddAccount,
    super.key,
  });

  final String userId;
  final Future<void> Function(BuildContext context) onAddAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(mailboxAccountsProvider(userId));
    final receiveSettings = ref.watch(mailboxReceiveSettingsProvider(userId));
    final composeSettings = ref.watch(mailboxComposeSettingsProvider(userId));
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        title: const Text('设置'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _DarkGroup(
            title: '邮箱账号',
            children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('添加邮箱账号'),
                subtitle: const Text('添加后会立即测试 SMTP 和 IMAP 登录'),
                onTap: () => onAddAccount(context),
              ),
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('现有邮箱账号'),
                subtitle: Text(
                  accounts.valueOrNull?.isEmpty == false
                      ? '${accounts.valueOrNull!.length} 个账号'
                      : '暂无账号',
                ),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _MailboxAccountListPage(userId: userId),
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.network_check),
                title: const Text('测试连接状态'),
                subtitle: const Text('测试当前默认账号的 SMTP / IMAP 登录'),
                onTap: accounts.valueOrNull?.isNotEmpty == true
                    ? () => _testDefault(context, accounts.valueOrNull!.first)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 18),
          receiveSettings.when(
            loading: () => const _DarkCard(
              child: ListTile(
                leading: SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('收件设置'),
              ),
            ),
            error: (error, _) => _DarkCard(
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('收件设置读取失败'),
                subtitle: Text(error.toString()),
              ),
            ),
            data: (settings) => _DarkGroup(
              title: '收件设置',
              children: [
                ListTile(
                  leading: const Icon(Icons.inbox_outlined),
                  title: const Text('收件箱'),
                  subtitle: Text(settings.inboxName),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: accounts.valueOrNull?.isNotEmpty == true
                      ? () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => _MailboxAllInboxPage(
                                accounts: accounts.valueOrNull!,
                              ),
                            ),
                          )
                      : null,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.all_inbox_outlined),
                  title: const Text('所有邮件全部收取'),
                  subtitle: const Text('关闭时主界面只展示包含加密包的邮件'),
                  value: settings.receiveAll,
                  onChanged: (value) => _saveReceiveSettings(
                    ref,
                    settings.copyWith(receiveAll: value),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('邮件保存时间'),
                  subtitle: Text(
                    '加密包：${settings.encryptedRetention.label} · 普通邮件：'
                    '${settings.receiveAll ? settings.plainRetention.label : '不可用'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _MailboxRetentionPage(userId: userId),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          composeSettings.when(
            loading: () => const SizedBox.shrink(),
            error: (error, _) => _DarkCard(
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('邮件内容设置读取失败'),
                subtitle: Text(error.toString()),
              ),
            ),
            data: (settings) => _DarkGroup(
              title: '邮件发送内容',
              children: [
                ListTile(
                  leading: const Icon(Icons.subject_outlined),
                  title: const Text('邮件主题、正文自定义'),
                  subtitle: Text(
                    '${settings.subject}\n${settings.body}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _MailboxComposeSettingsPage(
                        userId: userId,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveReceiveSettings(
    WidgetRef ref,
    MailboxReceiveSettings settings,
  ) async {
    await ref.read(mailboxSettingsProvider).writeReceiveSettings(
          userId,
          settings,
        );
    ref.invalidate(mailboxReceiveSettingsProvider(userId));
  }

  Future<void> _testDefault(BuildContext context, MailboxAccount account) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: false,
      useSafeArea: true,
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width,
      ),
      backgroundColor: Colors.transparent,
      builder: (context) => FractionallySizedBox(
        widthFactor: 1,
        heightFactor: 0.86,
        child: _MailboxConnectivitySheet(account: account),
      ),
    );
  }
}

class _MailboxAllInboxPage extends StatefulWidget {
  const _MailboxAllInboxPage({required this.accounts});

  final List<MailboxAccount> accounts;

  @override
  State<_MailboxAllInboxPage> createState() => _MailboxAllInboxPageState();
}

class _MailboxAllInboxPageState extends State<_MailboxAllInboxPage> {
  late Future<List<MailboxMessage>> _future;
  late final Set<String> _selectedAccountIds =
      widget.accounts.map((account) => account.id).toSet();

  @override
  void initState() {
    super.initState();
    _future = const MailboxTransport()
        .fetchRecentForAccounts(widget.accounts, limitPerAccount: 50);
  }

  Future<void> _refresh() async {
    setState(() {
      _future = const MailboxTransport()
          .fetchRecentForAccounts(widget.accounts, limitPerAccount: 50);
    });
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        title: const Text('收件箱'),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<MailboxMessage>>(
          future: _future,
          builder: (context, snapshot) {
            final messages = (snapshot.data ?? const <MailboxMessage>[])
                .where((message) =>
                    _selectedAccountIds.contains(message.accountId))
                .toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _DarkGroup(
                  title: '邮箱筛选',
                  children: [
                    const ListTile(
                      leading: Icon(Icons.sync_outlined),
                      title: Text('增量读取'),
                      subtitle: Text('每个账号本次只读取最新 50 封邮件，下拉可再次刷新。'),
                    ),
                    for (final account in widget.accounts)
                      CheckboxListTile(
                        value: _selectedAccountIds.contains(account.id),
                        onChanged: (value) {
                          setState(() {
                            if (value == true) {
                              _selectedAccountIds.add(account.id);
                            } else {
                              _selectedAccountIds.remove(account.id);
                            }
                          });
                        },
                        title: Text(account.emailAddress),
                        subtitle: Text(account.provider),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator())
                else if (snapshot.hasError)
                  _DarkCard(
                    child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: const Text('读取收件箱失败'),
                      subtitle: Text(snapshot.error.toString()),
                    ),
                  )
                else if (messages.isEmpty)
                  const _DarkCard(
                    child: ListTile(
                      leading: Icon(Icons.inbox_outlined),
                      title: Text('暂无邮件'),
                    ),
                  )
                else
                  for (final message in messages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MailboxRawMessageCard(message: message),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MailboxRawMessageCard extends ConsumerWidget {
  const _MailboxRawMessageCard({required this.message});

  final MailboxMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).user;
    return _DarkCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message.subject,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('发件人：${message.from}'),
            Text('收件人：${message.to}'),
            Text('邮箱：${message.accountEmail}'),
            Text('时间：${message.date.toLocal()}'),
            const SizedBox(height: 8),
            SelectableText(message.body.isEmpty ? '(无正文)' : message.body),
            if (message.htmlBody != null && message.htmlBody!.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _openHtml(context, message.htmlBody!),
                  icon: const Icon(Icons.open_in_browser_outlined),
                  label: const Text('打开 HTML'),
                ),
              ),
            if (message.attachments.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                  '附件：${message.attachments.map((item) => item.fileName).join('、')}'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: user == null
                      ? null
                      : () => _processPackages(context, ref, user),
                  icon: const Icon(Icons.lock_open_outlined),
                  label: const Text('解析加密包'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _processPackages(
    BuildContext context,
    WidgetRef ref,
    dynamic user,
  ) async {
    var imported = 0;
    for (final attachment in message.attachments) {
      if (!attachment.fileName
              .endsWith(MailboxPackageService.attachmentExtension) &&
          attachment.contentType !=
              MailboxPackageService.attachmentContentType) {
        continue;
      }
      final parsed =
          await ref.read(mailboxPackageServiceProvider).parse(attachment.bytes);
      await _saveSenderPublicKeyIfPresent(ref, user.id, message, parsed);
      final ok =
          await ref.read(mailboxPackageServiceProvider).processIntoLocalChat(
                userId: user.id,
                user: user,
                package: parsed,
              );
      if (ok) imported += 1;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(imported > 0 ? '已导入 $imported 个加密包' : '没有新的可导入加密包')),
      );
    }
  }

  Future<void> _openHtml(BuildContext context, String html) async {
    final uri = Uri.dataFromString(
      html,
      mimeType: 'text/html',
      encoding: utf8,
    );
    final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!opened && context.mounted) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('HTML 邮件')),
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(html),
            ),
          ),
        ),
      );
    }
  }
}

class _MailboxComposeSettingsPage extends ConsumerStatefulWidget {
  const _MailboxComposeSettingsPage({required this.userId});

  final String userId;

  @override
  ConsumerState<_MailboxComposeSettingsPage> createState() =>
      _MailboxComposeSettingsPageState();
}

class _MailboxComposeSettingsPageState
    extends ConsumerState<_MailboxComposeSettingsPage> {
  final _subjectController = TextEditingController();
  final _bodyController = TextEditingController();

  @override
  void dispose() {
    _subjectController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(mailboxComposeSettingsProvider(widget.userId));
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        title: const Text('邮件主题、正文'),
      ),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _MailboxEmptyView(text: error.toString()),
        data: (data) {
          if (_subjectController.text.isEmpty) {
            _subjectController.text = data.subject;
          }
          if (_bodyController.text.isEmpty) {
            _bodyController.text = data.body;
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _subjectController,
                decoration: const InputDecoration(labelText: '邮件主题'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bodyController,
                minLines: 6,
                maxLines: 10,
                decoration: const InputDecoration(labelText: '邮件正文'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _save,
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _save() async {
    await ref.read(mailboxSettingsProvider).writeComposeSettings(
          widget.userId,
          MailboxComposeSettings(
            subject: _subjectController.text.trim().isEmpty
                ? MailboxComposeSettings.defaultSubject
                : _subjectController.text.trim(),
            body: _bodyController.text.trim().isEmpty
                ? MailboxComposeSettings.defaultBody
                : _bodyController.text.trim(),
          ),
        );
    ref.invalidate(mailboxComposeSettingsProvider(widget.userId));
    if (mounted) Navigator.of(context).pop();
  }
}

class _MailboxAccountListPage extends ConsumerWidget {
  const _MailboxAccountListPage({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(mailboxAccountsProvider(userId));
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        title: const Text('现有邮箱账号'),
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _MailboxEmptyView(text: error.toString()),
        data: (items) {
          if (items.isEmpty) return const _MailboxEmptyView(text: '暂无邮箱账号');
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final account = items[index];
              return _DarkCard(
                child: ListTile(
                  leading: const Icon(Icons.alternate_email),
                  title: Text(account.emailAddress),
                  subtitle: Text(
                    '${account.provider}\nSMTP ${account.smtpHost}:${account.smtpPort} · IMAP ${account.imapHost}:${account.imapPort}',
                  ),
                  isThreeLine: true,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _MailboxRetentionPage extends ConsumerWidget {
  const _MailboxRetentionPage({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsValue = ref.watch(mailboxReceiveSettingsProvider(userId));
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        title: const Text('邮件保存时间'),
      ),
      body: settingsValue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _MailboxEmptyView(text: error.toString()),
        data: (settings) {
          final plainEnabled = settings.receiveAll;
          final colorScheme = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _DarkGroup(
                title: '保存时间',
                children: [
                  ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: const Text('包含加密包的邮件'),
                    subtitle: Text(settings.encryptedRetention.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _pickRetention(
                      context: context,
                      ref: ref,
                      settings: settings,
                      encrypted: true,
                    ),
                  ),
                  ListTile(
                    enabled: plainEnabled,
                    leading: Icon(
                      Icons.mail_outline,
                      color: plainEnabled
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    ),
                    title: Text(
                      '不包含加密包的邮件',
                      style: TextStyle(
                        color: plainEnabled
                            ? colorScheme.onSurface
                            : colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                    ),
                    subtitle: Text(
                      plainEnabled
                          ? settings.plainRetention.label
                          : '开启所有邮件全部收取后可选择',
                      style: TextStyle(
                        color: plainEnabled
                            ? colorScheme.onSurfaceVariant
                            : colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.4),
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right,
                      color: plainEnabled
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    ),
                    onTap: plainEnabled
                        ? () => _pickRetention(
                              context: context,
                              ref: ref,
                              settings: settings,
                              encrypted: false,
                            )
                        : null,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickRetention({
    required BuildContext context,
    required WidgetRef ref,
    required MailboxReceiveSettings settings,
    required bool encrypted,
  }) async {
    final current =
        encrypted ? settings.encryptedRetention : settings.plainRetention;
    final selected = await showModalBottomSheet<MailRetentionPeriod>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) {
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final period in MailRetentionPeriod.values)
                ListTile(
                  title: Text(period.label),
                  trailing: period == current ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(context).pop(period),
                ),
            ],
          ),
        );
      },
    );
    if (selected == null) return;
    final next = encrypted
        ? settings.copyWith(encryptedRetention: selected)
        : settings.copyWith(plainRetention: selected);
    await ref.read(mailboxSettingsProvider).writeReceiveSettings(userId, next);
    ref.invalidate(mailboxReceiveSettingsProvider(userId));
  }
}

class _MailboxListView extends ConsumerWidget {
  const _MailboxListView({
    required this.userId,
    required this.accounts,
    this.accountLoading = false,
    required this.onSelect,
    required this.onRefresh,
  });

  final String userId;
  final List<MailboxAccount> accounts;
  final bool accountLoading;
  final ValueChanged<_MailboxThreadSummary> onSelect;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final inbox = ref.watch(mailboxInboxProvider(userId));
    final isFetching = ref.watch(mailboxFetchingProvider(userId));
    final receiveSettings = ref.watch(mailboxReceiveSettingsProvider(userId));
    final contacts = ref.watch(mailboxContactsProvider(userId)).valueOrNull ??
        const <MailboxContact>[];
    final cachedMessages = inbox.valueOrNull;
    final showFetching = accountLoading ||
        isFetching && (cachedMessages == null || cachedMessages.isEmpty);
    final settings =
        receiveSettings.valueOrNull ?? const MailboxReceiveSettings();
    final account = accounts.isNotEmpty
        ? accounts.first
        : _fallbackMailboxAccount(
            cachedMessages ?? const <MailboxMessage>[],
            contacts,
          );
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            account.emailAddress.isEmpty ? '邮箱模式' : account.emailAddress,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          if (receiveSettings.valueOrNull?.receiveAll != true)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                '当前仅展示包含加密包的邮件',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ),
          if (showFetching)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在获取新邮件',
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          inbox.when(
            skipLoadingOnRefresh: true,
            loading: () => cachedMessages == null
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : _MailboxThreadList(
                    messages: cachedMessages,
                    settings: settings,
                    contacts: contacts,
                    account: account,
                    onSelect: onSelect,
                  ),
            error: (error, _) => _DarkCard(
              child: ListTile(
                leading: const Icon(Icons.error_outline),
                title: const Text('接收邮件失败'),
                subtitle: Text(error.toString()),
              ),
            ),
            data: (messages) => _MailboxThreadList(
              messages: messages,
              settings: settings,
              contacts: contacts,
              account: account,
              onSelect: onSelect,
            ),
          ),
        ],
      ),
    );
  }
}

class _MailboxThreadList extends StatelessWidget {
  const _MailboxThreadList({
    required this.messages,
    required this.settings,
    required this.contacts,
    required this.account,
    required this.onSelect,
  });

  final List<MailboxMessage> messages;
  final MailboxReceiveSettings settings;
  final List<MailboxContact> contacts;
  final MailboxAccount account;
  final ValueChanged<_MailboxThreadSummary> onSelect;

  @override
  Widget build(BuildContext context) {
    final blockedEmails = contacts
        .where((contact) => contact.blocked)
        .expand((contact) => contact.emailAddresses)
        .map((email) => email.toLowerCase())
        .toSet();
    final threads = _mergeContactThreads(
      _buildThreadSummaries(messages, settings, blockedEmails),
      contacts,
      account,
    );
    if (threads.isEmpty) {
      return const _DarkCard(
        child: ListTile(
          leading: Icon(Icons.inbox_outlined),
          title: Text('暂无可展示邮件'),
          subtitle: Text('后台会自动通过 IMAP 获取新邮件'),
        ),
      );
    }
    return Column(
      children: [
        for (final thread in threads)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _MailThreadTile(
              thread: thread,
              onTap: () => onSelect(thread),
            ),
          ),
      ],
    );
  }
}

MailboxAccount _fallbackMailboxAccount(
  List<MailboxMessage> messages,
  List<MailboxContact> contacts,
) {
  final email = messages.isNotEmpty
      ? messages.first.accountEmail
      : contacts.isNotEmpty && contacts.first.emailAddresses.isNotEmpty
          ? contacts.first.emailAddresses.first
          : '';
  return MailboxAccount(
    id: 'mailbox-local-cache',
    provider: 'Local cache',
    emailAddress: email,
    password: '',
    smtpHost: '',
    smtpPort: 465,
    smtpSocketMode: MailSocketMode.ssl,
    imapHost: '',
    imapPort: 993,
    imapSocketMode: MailSocketMode.ssl,
    createdAt: 0,
    updatedAt: 0,
  );
}

class _MailboxThreadSummary {
  const _MailboxThreadSummary({
    required this.sender,
    required this.messages,
    this.contact,
  });

  final String sender;
  final List<MailboxMessage> messages;
  final MailboxContact? contact;

  MailboxMessage get latest => messages.first;
  int get count => messages.length;
}

String _threadDisplayTitle(
  _MailboxThreadSummary thread,
  List<MailboxContact> contacts,
) {
  final contact =
      thread.contact ?? _findMailboxContact(contacts, thread.sender);
  final remark = contact?.remark?.trim();
  if (remark != null && remark.isNotEmpty) return remark;
  final name = contact?.displayName.trim();
  if (name != null && name.isNotEmpty) return name;
  return thread.sender;
}

MailboxContact? _findMailboxContact(
  List<MailboxContact> contacts,
  String email,
) {
  final normalized = email.toLowerCase();
  for (final contact in contacts) {
    final emails = contact.emailAddresses.map((item) => item.toLowerCase());
    if (emails.contains(normalized)) return contact;
  }
  return null;
}

String _mailboxContactConversationId(MailboxContact contact) {
  return 'mailcontact_${contact.id}';
}

List<_MailboxThreadSummary> _buildThreadSummaries(
  List<MailboxMessage> messages,
  MailboxReceiveSettings settings,
  Set<String> blockedEmails,
) {
  final grouped = <String, List<MailboxMessage>>{};
  final now = DateTime.now();
  for (final message in messages) {
    final hasPackage = mailboxMessageContainsEncryptedPackage(message);
    if (!hasPackage) continue;
    final retention =
        hasPackage ? settings.encryptedRetention : settings.plainRetention;
    final duration = retention.duration;
    if (duration != null && message.date.isBefore(now.subtract(duration))) {
      continue;
    }
    final key = _extractEmail(message.from).toLowerCase();
    if (blockedEmails.contains(key)) continue;
    grouped.putIfAbsent(key, () => <MailboxMessage>[]).add(message);
  }
  final threads = grouped.entries.map((entry) {
    final items = [...entry.value]..sort((a, b) => b.date.compareTo(a.date));
    return _MailboxThreadSummary(sender: entry.key, messages: items);
  }).toList()
    ..sort((a, b) => b.latest.date.compareTo(a.latest.date));
  return threads;
}

List<_MailboxThreadSummary> _mergeContactThreads(
  List<_MailboxThreadSummary> threads,
  List<MailboxContact> contacts,
  MailboxAccount account,
) {
  final result = [...threads];
  final existing = result.map((thread) => thread.sender.toLowerCase()).toSet();
  for (final contact in contacts) {
    if (contact.blocked || contact.emailAddresses.isEmpty) continue;
    final primary = (contact.preferredEmail?.trim().isNotEmpty == true
            ? contact.preferredEmail!
            : contact.emailAddresses.first)
        .toLowerCase();
    final existingIndex = result.indexWhere((thread) {
      final sender = thread.sender.toLowerCase();
      final emails = contact.emailAddresses.map((email) => email.toLowerCase());
      return emails.contains(sender);
    });
    if (existingIndex >= 0) {
      result[existingIndex] = _MailboxThreadSummary(
        sender: result[existingIndex].sender,
        messages: result[existingIndex].messages,
        contact: contact,
      );
      continue;
    }
    if (existing.contains(primary)) continue;
    result.add(
      _MailboxThreadSummary(
        sender: primary,
        contact: contact,
        messages: [
          MailboxMessage(
            id: 'mailcontact_${contact.id}',
            accountId: account.id,
            accountEmail: account.emailAddress,
            from: primary,
            to: account.emailAddress,
            subject: '邮箱联系人',
            body: '',
            date: DateTime.fromMillisecondsSinceEpoch(contact.updatedAt),
            isMine: false,
          ),
        ],
      ),
    );
  }
  result.sort((a, b) => b.latest.date.compareTo(a.latest.date));
  return result;
}

String? _localPlaintextFromHeader(String headerJson) {
  try {
    final decoded = jsonDecode(headerJson);
    if (decoded is Map<String, dynamic>) {
      return decoded['localPlaintext']?.toString();
    }
    if (decoded is Map) {
      return decoded['localPlaintext']?.toString();
    }
  } catch (_) {
    return null;
  }
  return null;
}

List<MailboxAttachment> _encryptedPackageAttachments(MailboxMessage message) {
  return message.attachments
      .where((attachment) =>
          attachment.fileName
              .endsWith(MailboxPackageService.attachmentExtension) ||
          attachment.contentType == MailboxPackageService.attachmentContentType)
      .toList(growable: false);
}

Future<MailboxPackageParseResult?> _tryDecodeMessagePackage(
  WidgetRef ref,
  MailboxMessage message, {
  String? userId,
}) async {
  final attachments = _encryptedPackageAttachments(message);
  if (attachments.isEmpty) return null;
  for (final attachment in attachments) {
    try {
      final parsed =
          await ref.read(mailboxPackageServiceProvider).parse(attachment.bytes);
      if (userId != null) {
        await _saveSenderPublicKeyIfPresent(ref, userId, message, parsed);
      }
      return parsed;
    } catch (_) {
      // Try the next encrypted package attachment before giving up.
    }
  }
  return null;
}

Future<void> _saveSenderPublicKeyIfPresent(
  WidgetRef ref,
  String userId,
  MailboxMessage message,
  MailboxPackageParseResult parsed,
) async {
  final raw = parsed.senderPublicKeyPackageJson;
  if (raw == null || raw.trim().isEmpty) return;
  final publicKey =
      ref.read(mailboxPackageServiceProvider).parsePublicKeyPackage(raw);
  final localRecord = await ref.read(identityKeyRecordProvider.future);
  if (localRecord?.fingerprint == publicKey.publicFingerprint) return;
  final senderEmail = _extractEmail(message.from).toLowerCase();
  final settings = ref.read(mailboxSettingsProvider);
  final contacts = [...await settings.listContacts(userId)];
  final now = DateTime.now().millisecondsSinceEpoch;
  final index = contacts.indexWhere((contact) => contact.emailAddresses
      .map((email) => email.toLowerCase())
      .contains(senderEmail));
  final next = index >= 0
      ? contacts[index].publicKeyFingerprint == publicKey.publicFingerprint
          ? contacts[index]
          : contacts[index].copyWith(
              pendingPublicKeyPackageJson: publicKey.rawJson,
              pendingPublicKeyFingerprint: publicKey.publicFingerprint,
              updatedAt: now,
            )
      : MailboxContact(
          id: 'mail_contact_${now}_${Random.secure().nextInt(99999)}',
          displayName: publicKey.displayName.trim().isEmpty
              ? senderEmail
              : publicKey.displayName.trim(),
          emailAddresses: [senderEmail],
          pendingPublicKeyPackageJson: publicKey.rawJson,
          pendingPublicKeyFingerprint: publicKey.publicFingerprint,
          createdAt: now,
          updatedAt: now,
        );
  await settings.upsertContact(userId, next);
  ref.invalidate(mailboxContactsProvider(userId));
}

String _packagePreviewText(MailboxPackageParseResult? package) {
  if (package == null) return '未成功解密';
  if (package.fileType == 'keyTransfer') return '收到公钥，等待确认';
  return package.message.isEmpty ? '未成功解密' : package.message;
}

class _MailboxThreadView extends ConsumerStatefulWidget {
  const _MailboxThreadView({
    required this.userId,
    required this.account,
    required this.thread,
    required this.onSent,
  });

  final String userId;
  final MailboxAccount account;
  final _MailboxThreadSummary thread;
  final VoidCallback onSent;

  @override
  ConsumerState<_MailboxThreadView> createState() => _MailboxThreadViewState();
}

class _MailboxThreadViewState extends ConsumerState<_MailboxThreadView> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<MailboxMessage> _localMessages = [];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _localMessages.addAll(widget.thread.messages.reversed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.thread.contact != null) _loadCachedContactMessages();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final latest = widget.thread.latest;
    final recipient = _replyRecipient(latest, widget.account);
    setState(() => _sending = true);
    try {
      final user = ref.read(sessionControllerProvider).user;
      final material =
          await ref.read(identityKeyManagerProvider).readMaterial();
      final recipientPublicKey = widget.thread.contact?.publicKeyPackageJson;
      if (user == null ||
          material == null ||
          recipientPublicKey == null ||
          recipientPublicKey.trim().isEmpty) {
        throw StateError('Missing local private key or recipient public key.');
      }
      final compose = await ref
          .read(mailboxSettingsProvider)
          .readComposeSettings(widget.userId);
      final publicKeyPackage =
          ref.read(mailboxPackageServiceProvider).buildPublicKeyPackage(
                user: user,
                record: material.record,
              );
      final package =
          await ref.read(mailboxPackageServiceProvider).buildChatMessagePackage(
                message: text,
                sender: widget.account.emailAddress,
                sequence: _localMessages.length + 1,
                recipientPublicKeyPackageJson: recipientPublicKey,
                senderKeyMaterial: material,
                senderPublicKeyPackageJson: publicKeyPackage,
              );
      await const MailboxTransport().send(
        account: widget.account,
        to: recipient,
        subject: latest.subject.startsWith('Re:')
            ? latest.subject
            : 'Re: ${latest.subject}',
        body: compose.body,
        attachment: MailboxAttachment(
          fileName:
              '${package.packageId}${MailboxPackageService.attachmentExtension}',
          contentType: MailboxPackageService.attachmentContentType,
          bytes: package.bytes,
        ),
      );
      if (widget.thread.contact != null) {
        await _writeLocalSentMessage(text);
      }
      _controller.clear();
      setState(() {
        _localMessages.add(
          MailboxMessage(
            id: 'local_${DateTime.now().microsecondsSinceEpoch}',
            accountId: widget.account.id,
            accountEmail: widget.account.emailAddress,
            from: widget.account.emailAddress,
            to: recipient,
            subject: latest.subject,
            body: text,
            date: DateTime.now(),
            isMine: true,
          ),
        );
      });
      widget.onSent();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('发送失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadCachedContactMessages() async {
    final contact = widget.thread.contact;
    if (contact == null) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(contact);
    final messages = await cache.readMessages(widget.userId, conversationId);
    final plaintext =
        await cache.readPlaintextIndex(widget.userId, conversationId);
    if (!mounted || messages.isEmpty) return;
    final sortedMessages = [...messages]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final cachedMessages = sortedMessages.map(
      (message) {
        final isMine = message.senderUserId == widget.userId;
        final localText = plaintext[message.id] ??
            _localPlaintextFromHeader(message.headerJson);
        return MailboxMessage(
          id: message.id,
          accountId: widget.account.id,
          accountEmail: widget.account.emailAddress,
          from: isMine ? widget.account.emailAddress : widget.thread.sender,
          to: isMine ? widget.thread.sender : widget.account.emailAddress,
          subject: '邮箱联系人',
          body: localText ?? (isMine ? '' : '未成功解密'),
          date: message.createdAt,
          isMine: isMine,
        );
      },
    ).toList(growable: false);
    setState(() {
      final hasOnlyContactPlaceholder = _localMessages.length == 1 &&
          _localMessages.first.id.startsWith('mailcontact_') &&
          _encryptedPackageAttachments(_localMessages.first).isEmpty;
      if (hasOnlyContactPlaceholder) {
        _localMessages.clear();
      }
      final existingIds = _localMessages.map((message) => message.id).toSet();
      _localMessages.addAll(
        cachedMessages.where((message) => !existingIds.contains(message.id)),
      );
      _localMessages.sort((a, b) => a.date.compareTo(b.date));
    });
  }

  Future<void> _writeLocalSentMessage(String text) async {
    final contact = widget.thread.contact;
    if (contact == null) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(contact);
    final now = DateTime.now();
    final title = contact.remark?.isNotEmpty == true
        ? contact.remark!
        : contact.displayName;
    final conversations = [...await cache.readConversations(widget.userId)];
    final summary = ConversationSummary(
      id: conversationId,
      title: title,
      createdByUserId: widget.userId,
      kind: 'mailbox',
      updatedAt: now,
    );
    final index = conversations.indexWhere((item) => item.id == conversationId);
    if (index >= 0) {
      conversations[index] = summary;
    } else {
      conversations.add(summary);
    }
    await cache.writeConversations(widget.userId, conversations);
    final messageId = 'mailcontact_msg_${now.microsecondsSinceEpoch}';
    final messages = [
      ...await cache.readMessages(widget.userId, conversationId),
      CiphertextMessage(
        id: messageId,
        conversationId: conversationId,
        senderUserId: widget.userId,
        senderDeviceId: 'mailbox-local-sent',
        ciphertext: 'mailbox-local-sent',
        nonce: '',
        headerJson: jsonEncode({
          'source': 'mailboxContactLocalSent',
          'contactId': contact.id,
          'localPlaintext': text,
        }),
        createdAt: now,
      ),
    ];
    await cache.writeMessages(widget.userId, conversationId, messages);
    await cache.writePlaintext(widget.userId, conversationId, messageId, text);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            itemCount: _localMessages.length,
            itemBuilder: (context, index) {
              final message = _localMessages[index];
              return _MailBubble(userId: widget.userId, message: message);
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, max(8, bottomInset)),
            child: Row(
              children: [
                IconButton(
                  tooltip: '附件',
                  onPressed: null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    decoration: const InputDecoration(
                      hintText: '输入邮件内容',
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(22)),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                IconButton.filled(
                  tooltip: '发送',
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _replyRecipient(MailboxMessage message, MailboxAccount account) {
    final from = _extractEmail(message.from);
    if (from.toLowerCase() == account.emailAddress.toLowerCase()) {
      return _extractEmail(message.to);
    }
    return from;
  }
}

class _MailboxThreadSettingsSheet extends ConsumerWidget {
  const _MailboxThreadSettingsSheet({
    required this.userId,
    required this.thread,
  });

  final String userId;
  final _MailboxThreadSummary thread;

  String get _senderEmail => thread.sender.toLowerCase();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(mailboxContactsProvider(userId)).valueOrNull ??
        const <MailboxContact>[];
    final contact = _findContact(contacts);
    return SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Text('聊天设置', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.vpn_key_outlined),
            title: const Text('查看对方公钥'),
            subtitle: Text(contact?.publicKeyFingerprint ?? '尚未保存对方公钥'),
            onTap: contact?.publicKeyPackageJson == null
                ? null
                : () => _showText(context, contact!.publicKeyPackageJson!),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_outlined),
            title: const Text('添加到联系人'),
            subtitle: const Text('归类为邮箱联系人'),
            onTap: () => _addToContacts(context, ref, contact),
          ),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: const Text('修改备注'),
            subtitle: Text(
                contact?.remark?.isNotEmpty == true ? contact!.remark! : '未设置'),
            onTap: () => _editRemark(context, ref, contact),
          ),
          ListTile(
            leading: const Icon(Icons.alternate_email),
            title: const Text('新增对方邮箱'),
            subtitle: Text(contact?.emailAddresses.join('，') ?? _senderEmail),
            onTap: () => _addEmail(context, ref, contact),
          ),
          ListTile(
            leading: const Icon(Icons.block_outlined),
            title: Text(contact?.blocked == true ? '取消拉黑' : '拉黑'),
            subtitle: const Text('拉黑后邮箱主界面不再显示这个发件人的加密包'),
            onTap: () => _toggleBlocked(context, ref, contact),
          ),
        ],
      ),
    );
  }

  MailboxContact? _findContact(List<MailboxContact> contacts) {
    for (final contact in contacts) {
      final emails = contact.emailAddresses.map((email) => email.toLowerCase());
      if (emails.contains(_senderEmail)) return contact;
    }
    return null;
  }

  Future<MailboxContact> _ensureContact(
    WidgetRef ref,
    MailboxContact? existing,
  ) async {
    if (existing != null) return existing;
    final now = DateTime.now().millisecondsSinceEpoch;
    final contact = MailboxContact(
      id: 'mail_contact_${now}_${Random.secure().nextInt(99999)}',
      displayName: _senderEmail,
      emailAddresses: [_senderEmail],
      createdAt: now,
      updatedAt: now,
    );
    await ref.read(mailboxSettingsProvider).upsertContact(userId, contact);
    ref.invalidate(mailboxContactsProvider(userId));
    return contact;
  }

  Future<void> _addToContacts(
    BuildContext context,
    WidgetRef ref,
    MailboxContact? contact,
  ) async {
    await _ensureContact(ref, contact);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已添加为邮箱联系人')),
      );
    }
  }

  Future<void> _editRemark(
    BuildContext context,
    WidgetRef ref,
    MailboxContact? contact,
  ) async {
    final base = await _ensureContact(ref, contact);
    if (!context.mounted) return;
    final controller = TextEditingController(text: base.remark ?? '');
    final remark = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改备注'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '备注'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (remark == null) return;
    await ref.read(mailboxSettingsProvider).upsertContact(
          userId,
          base.copyWith(
            remark: remark,
            displayName: remark.isEmpty ? base.displayName : remark,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    ref.invalidate(mailboxContactsProvider(userId));
  }

  Future<void> _addEmail(
    BuildContext context,
    WidgetRef ref,
    MailboxContact? contact,
  ) async {
    final base = await _ensureContact(ref, contact);
    if (!context.mounted) return;
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('新增对方邮箱'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: '邮箱地址'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (email == null || !email.contains('@')) return;
    final emails = {...base.emailAddresses, email}.toList();
    await ref.read(mailboxSettingsProvider).upsertContact(
          userId,
          base.copyWith(
            emailAddresses: emails,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    ref.invalidate(mailboxContactsProvider(userId));
  }

  Future<void> _toggleBlocked(
    BuildContext context,
    WidgetRef ref,
    MailboxContact? contact,
  ) async {
    final base = await _ensureContact(ref, contact);
    await ref.read(mailboxSettingsProvider).upsertContact(
          userId,
          base.copyWith(
            blocked: !base.blocked,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
    ref.invalidate(mailboxContactsProvider(userId));
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _showText(BuildContext context, String text) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(text),
      ),
    );
  }
}

class _SendToAddressSheet extends ConsumerStatefulWidget {
  const _SendToAddressSheet({
    required this.userId,
    required this.account,
    required this.onSent,
  });

  final String userId;
  final MailboxAccount account;
  final VoidCallback onSent;

  @override
  ConsumerState<_SendToAddressSheet> createState() =>
      _SendToAddressSheetState();
}

class _SendToAddressSheetState extends ConsumerState<_SendToAddressSheet> {
  final _toController = TextEditingController();
  final _subjectController = TextEditingController();
  final _bodyController = TextEditingController();
  final _publicKeyController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _toController.dispose();
    _subjectController.dispose();
    _bodyController.dispose();
    _publicKeyController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final to = _toController.text.trim();
    final subject = _subjectController.text.trim();
    final body = _bodyController.text.trim();
    if (!to.contains('@') || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写收件邮箱和要加密发送的内容')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final compose = await ref
          .read(mailboxSettingsProvider)
          .readComposeSettings(widget.userId);
      final user = ref.read(sessionControllerProvider).user;
      final material =
          await ref.read(identityKeyManagerProvider).readMaterial();
      final recipientPublicKey = _publicKeyController.text.trim();
      if (user == null || material == null || recipientPublicKey.isEmpty) {
        throw StateError('Missing local private key or recipient public key.');
      }
      ref
          .read(mailboxPackageServiceProvider)
          .parsePublicKeyPackage(recipientPublicKey);
      final publicKeyPackage =
          ref.read(mailboxPackageServiceProvider).buildPublicKeyPackage(
                user: user,
                record: material.record,
              );
      final package =
          await ref.read(mailboxPackageServiceProvider).buildChatMessagePackage(
                message: body,
                sender: widget.account.emailAddress,
                sequence: 1,
                recipientPublicKeyPackageJson: recipientPublicKey,
                senderKeyMaterial: material,
                senderPublicKeyPackageJson: publicKeyPackage,
              );
      await const MailboxTransport().send(
        account: widget.account,
        to: to,
        subject: subject.isEmpty ? compose.subject : subject,
        body: compose.body,
        attachment: MailboxAttachment(
          fileName:
              '${package.packageId}${MailboxPackageService.attachmentExtension}',
          contentType: MailboxPackageService.attachmentContentType,
          bytes: package.bytes,
        ),
      );
      widget.onSent();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('邮件已发送')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('发送失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '向指定邮箱发送',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: colorScheme.onSurface,
                  ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _toController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '收件邮箱'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _subjectController,
              decoration: const InputDecoration(labelText: '主题'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _bodyController,
              minLines: 5,
              maxLines: 8,
              decoration: const InputDecoration(labelText: '正文'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _publicKeyController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '收件人公钥包',
                hintText: '粘贴 .e2eepub 内容后才可以加密发送',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
              label: const Text('发送'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MailboxConfigureSheet extends StatefulWidget {
  const _MailboxConfigureSheet();

  @override
  State<_MailboxConfigureSheet> createState() => _MailboxConfigureSheetState();
}

class _MailboxConfigureSheetState extends State<_MailboxConfigureSheet> {
  MailboxProviderPreset? _preset = mailboxProviderPresets.first;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  late final _smtpController = TextEditingController(text: _preset!.smtpHost);
  late final _smtpPortController =
      TextEditingController(text: _preset!.smtpPort.toString());
  late final _imapController = TextEditingController(text: _preset!.imapHost);
  late final _imapPortController =
      TextEditingController(text: _preset!.imapPort.toString());
  MailSocketMode _smtpMode = MailSocketMode.ssl;
  MailSocketMode _imapMode = MailSocketMode.ssl;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _smtpController.dispose();
    _smtpPortController.dispose();
    _imapController.dispose();
    _imapPortController.dispose();
    super.dispose();
  }

  void _selectPreset(MailboxProviderPreset? preset) {
    setState(() {
      _preset = preset;
      if (preset != null) {
        _smtpController.text = preset.smtpHost;
        _smtpPortController.text = preset.smtpPort.toString();
        _smtpMode = preset.smtpSocketMode;
        _imapController.text = preset.imapHost;
        _imapPortController.text = preset.imapPort.toString();
        _imapMode = preset.imapSocketMode;
      }
    });
  }

  void _submit() {
    final email = _emailController.text.trim();
    final smtpHost = _smtpController.text.trim();
    final imapHost = _imapController.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效邮箱地址')),
      );
      return;
    }
    if (_passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入邮箱密码或授权码')),
      );
      return;
    }
    if (smtpHost.isEmpty || imapHost.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写 SMTP 和 IMAP 服务器')),
      );
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    Navigator.of(context).pop(
      MailboxAccount(
        id: 'mailbox_$now',
        provider: _preset?.name ?? '自定义',
        emailAddress: email,
        password: _passwordController.text,
        smtpHost: smtpHost,
        smtpPort: int.tryParse(_smtpPortController.text.trim()) ?? 465,
        smtpSocketMode: _smtpMode,
        imapHost: imapHost,
        imapPort: int.tryParse(_imapPortController.text.trim()) ?? 993,
        imapSocketMode: _imapMode,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '配置邮箱',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: colorScheme.onSurface,
                  ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in mailboxProviderPresets)
                  ChoiceChip(
                    label: Text(preset.name),
                    selected: _preset?.name == preset.name,
                    onSelected: (_) => _selectPreset(preset),
                  ),
                ChoiceChip(
                  label: const Text('自定义'),
                  selected: _preset == null,
                  onSelected: (_) => _selectPreset(null),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '邮箱地址'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '密码或授权码'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _smtpController,
                    decoration: const InputDecoration(labelText: 'SMTP 服务器'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _smtpPortController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '端口'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _SocketModeSelector(
              label: 'SMTP 加密',
              value: _smtpMode,
              onChanged: (value) => setState(() => _smtpMode = value),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _imapController,
                    decoration: const InputDecoration(labelText: 'IMAP 服务器'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _imapPortController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '端口'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _SocketModeSelector(
              label: 'IMAP 加密',
              value: _imapMode,
              onChanged: (value) => setState(() => _imapMode = value),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.arrow_forward),
              label: const Text('下一步'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SocketModeSelector extends StatelessWidget {
  const _SocketModeSelector({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final MailSocketMode value;
  final ValueChanged<MailSocketMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SegmentedButton<MailSocketMode>(
            segments: [
              for (final mode in MailSocketMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {value},
            onSelectionChanged: (next) => onChanged(next.first),
          ),
        ),
      ],
    );
  }
}

class _MailboxConnectivitySheet extends StatefulWidget {
  const _MailboxConnectivitySheet({required this.account});

  final MailboxAccount account;

  @override
  State<_MailboxConnectivitySheet> createState() =>
      _MailboxConnectivitySheetState();
}

class _MailboxConnectivitySheetState extends State<_MailboxConnectivitySheet> {
  MailboxConnectionResult? _result;
  String? _checkingLabel = '正在检查SMTP登录';

  @override
  void initState() {
    super.initState();
    unawaited(_runChecks());
  }

  Future<void> _runChecks() async {
    try {
      final smtpFuture =
          const MailboxTransport().testConnection(widget.account);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (mounted) setState(() => _checkingLabel = '正在测试IMAP登录');
      final result = await smtpFuture;
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _result = MailboxConnectionResult(
            smtpOk: false,
            imapOk: false,
            smtpMessage: error.toString(),
            imapMessage: error.toString(),
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final ok = result?.ok == true;
    final done = result != null;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              const Spacer(),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, animation) {
                  return ScaleTransition(scale: animation, child: child);
                },
                child: !done
                    ? const SizedBox.square(
                        key: ValueKey('loading'),
                        dimension: 56,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      )
                    : Icon(
                        ok ? Icons.check_circle : Icons.error_outline,
                        key: ValueKey(ok ? 'done' : 'failed'),
                        size: 64,
                        color: ok
                            ? const Color(0xFF34C759)
                            : Theme.of(context).colorScheme.error,
                      ),
              ),
              const SizedBox(height: 18),
              Text(
                !done
                    ? _checkingLabel!
                    : ok
                        ? '邮箱连通性测试通过'
                        : '邮箱连通性测试失败',
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: colorScheme.onSurface),
              ),
              const SizedBox(height: 8),
              if (!done)
                Text(
                  '正在测试IMAP登录',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                )
              else
                Text(
                  [
                    'SMTP：${result.smtpOk ? '通过' : result.smtpMessage ?? '失败'}',
                    'IMAP：${result.imapOk ? '通过' : result.imapMessage ?? '失败'}',
                  ].join('\n'),
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 22),
              FilledButton(
                onPressed: done ? () => Navigator.of(context).pop(ok) : null,
                child: Text(ok ? '完成' : '关闭'),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _MailThreadTile extends ConsumerWidget {
  const _MailThreadTile({required this.thread, required this.onTap});

  final _MailboxThreadSummary thread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final latest = thread.latest;
    final hasPackage = mailboxMessageContainsEncryptedPackage(latest);
    final title = _threadDisplayTitle(
      thread,
      thread.contact == null ? const [] : [thread.contact!],
    );
    return _DarkCard(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: colorScheme.secondaryContainer,
          child: Text(
            _senderInitial(thread.sender),
            style: TextStyle(color: colorScheme.onSecondaryContainer),
          ),
        ),
        title: Text(title),
        subtitle: hasPackage
            ? FutureBuilder<MailboxPackageParseResult?>(
                future: _tryDecodeMessagePackage(ref, latest),
                builder: (context, snapshot) {
                  final text = snapshot.connectionState == ConnectionState.done
                      ? _packagePreviewText(snapshot.data)
                      : '正在解密...';
                  return Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  );
                },
              )
            : Text(
                '${thread.sender}\n邮箱联系人',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasPackage)
              Icon(
                Icons.lock_outline,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
            if (thread.count > 1)
              Text(
                '${thread.count}',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

class _MailBubble extends ConsumerWidget {
  const _MailBubble({required this.userId, required this.message});

  final String userId;
  final MailboxMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isMine = message.isMine;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isMine
        ? Theme.of(context).colorScheme.primaryContainer
        : isDark
            ? const Color(0xFF1C1C1E)
            : Colors.white;
    final textColor = isMine
        ? Theme.of(context).colorScheme.onPrimaryContainer
        : Theme.of(context).colorScheme.onSurface;
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isMine ? 18 : 4),
              bottomRight: Radius.circular(isMine ? 4 : 18),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMine ? '我' : message.from,
                style: TextStyle(
                  color: textColor.withValues(alpha: 0.72),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              if (isMine && _encryptedPackageAttachments(message).isEmpty)
                SelectableText(
                  message.body,
                  style: TextStyle(color: textColor),
                )
              else
                FutureBuilder<MailboxPackageParseResult?>(
                  future:
                      _tryDecodeMessagePackage(ref, message, userId: userId),
                  builder: (context, snapshot) {
                    final text =
                        snapshot.connectionState == ConnectionState.done
                            ? _packagePreviewText(snapshot.data)
                            : '正在解密...';
                    return SelectableText(
                      text,
                      style: TextStyle(color: textColor),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DarkGroup extends StatelessWidget {
  const _DarkGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            title,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
        ),
        _DarkCard(child: Column(children: children)),
      ],
    );
  }
}

class _DarkCard extends StatelessWidget {
  const _DarkCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DefaultTextStyle.merge(
      style: TextStyle(color: colorScheme.onSurface),
      child: IconTheme.merge(
        data: IconThemeData(color: colorScheme.onSurfaceVariant),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _MailboxEmptyView extends StatelessWidget {
  const _MailboxEmptyView({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

Color _mailboxBackground(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? Colors.black
      : const Color(0xFFF2F2F7);
}

String _extractEmail(String value) {
  final match =
      RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false)
          .firstMatch(value);
  return match?.group(0) ?? value.trim();
}

String _senderInitial(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.characters.first.toUpperCase();
}
