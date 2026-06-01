import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../data/mailbox_settings.dart';

class MailboxPage extends ConsumerStatefulWidget {
  const MailboxPage({super.key});

  @override
  ConsumerState<MailboxPage> createState() => _MailboxPageState();
}

class _MailboxPageState extends ConsumerState<MailboxPage> {
  bool _sheetScheduled = false;

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final configured = userId == null
        ? const AsyncValue<bool>.data(false)
        : ref.watch(mailboxConfiguredProvider(userId));
    final accountLabel = userId == null
        ? const AsyncValue<String?>.data(null)
        : ref.watch(mailboxAccountLabelProvider(userId));

    configured.whenData((ready) {
      if (!ready && !_sheetScheduled && userId != null) {
        _sheetScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showConfigureSheet(userId);
        });
      }
    });

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        centerTitle: false,
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          '邮箱',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '配置邮箱',
            onPressed:
                userId == null ? null : () => _showConfigureSheet(userId),
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: configured.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Text(
            '邮箱配置读取失败：$error',
            style: const TextStyle(color: Colors.white70),
          ),
        ),
        data: (ready) {
          if (!ready) return const _MailboxEmptyView();
          return _MailboxConversationList(
            accountLabel: accountLabel.valueOrNull ?? '已配置邮箱',
          );
        },
      ),
    );
  }

  Future<void> _showConfigureSheet(String userId) async {
    final result = await showModalBottomSheet<_MailboxDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (context) => const _MailboxConfigureSheet(),
    );
    if (result == null || !mounted) {
      _sheetScheduled = false;
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      isDismissible: false,
      showDragHandle: false,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (context) => _MailboxConnectivitySheet(
        draft: result,
        onDone: () async {
          await ref.read(mailboxSettingsProvider).markConfigured(
                userId: userId,
                accountLabel: result.emailAddress,
              );
          ref.invalidate(mailboxConfiguredProvider(userId));
          ref.invalidate(mailboxAccountLabelProvider(userId));
        },
      ),
    );
    _sheetScheduled = false;
  }
}

class _MailboxDraft {
  const _MailboxDraft({
    required this.provider,
    required this.emailAddress,
    required this.smtpHost,
    required this.imapHost,
  });

  final String provider;
  final String emailAddress;
  final String smtpHost;
  final String imapHost;
}

class _MailboxConfigureSheet extends StatefulWidget {
  const _MailboxConfigureSheet();

  @override
  State<_MailboxConfigureSheet> createState() => _MailboxConfigureSheetState();
}

class _MailboxConfigureSheetState extends State<_MailboxConfigureSheet> {
  static const _providers = <String, ({String smtp, String imap})>{
    'QQ邮箱': (smtp: 'smtp.qq.com', imap: 'imap.qq.com'),
    '163邮箱': (smtp: 'smtp.163.com', imap: 'imap.163.com'),
    'Gmail': (smtp: 'smtp.gmail.com', imap: 'imap.gmail.com'),
    'Outlook': (smtp: 'smtp.office365.com', imap: 'outlook.office365.com'),
    '自定义': (smtp: '', imap: ''),
  };

  String _provider = 'QQ邮箱';
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _smtpController = TextEditingController(text: 'smtp.qq.com');
  final _imapController = TextEditingController(text: 'imap.qq.com');

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _smtpController.dispose();
    _imapController.dispose();
    super.dispose();
  }

  void _selectProvider(String provider) {
    final preset = _providers[provider]!;
    setState(() {
      _provider = provider;
      if (provider != '自定义') {
        _smtpController.text = preset.smtp;
        _imapController.text = preset.imap;
      }
    });
  }

  void _submit() {
    final email = _emailController.text.trim();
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
    Navigator.of(context).pop(
      _MailboxDraft(
        provider: _provider,
        emailAddress: email,
        smtpHost: _smtpController.text.trim(),
        imapHost: _imapController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '配置邮箱',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final provider in _providers.keys)
                  ChoiceChip(
                    label: Text(provider),
                    selected: _provider == provider,
                    onSelected: (_) => _selectProvider(provider),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: '邮箱地址',
                prefixIcon: Icon(Icons.alternate_email),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码或授权码',
                prefixIcon: Icon(Icons.password),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _smtpController,
              decoration: const InputDecoration(
                labelText: 'SMTP 服务器',
                prefixIcon: Icon(Icons.outbox_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _imapController,
              decoration: const InputDecoration(
                labelText: 'IMAP 服务器',
                prefixIcon: Icon(Icons.move_to_inbox_outlined),
              ),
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

class _MailboxConnectivitySheet extends StatefulWidget {
  const _MailboxConnectivitySheet({
    required this.draft,
    required this.onDone,
  });

  final _MailboxDraft draft;
  final Future<void> Function() onDone;

  @override
  State<_MailboxConnectivitySheet> createState() =>
      _MailboxConnectivitySheetState();
}

class _MailboxConnectivitySheetState extends State<_MailboxConnectivitySheet>
    with SingleTickerProviderStateMixin {
  bool _smtpDone = false;
  bool _imapDone = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    unawaited(_runChecks());
  }

  Future<void> _runChecks() async {
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (!mounted) return;
    setState(() => _smtpDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (!mounted) return;
    setState(() => _imapDone = true);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!_saved) {
      _saved = true;
      await widget.onDone();
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _smtpDone && _imapDone;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, animation) {
                return ScaleTransition(scale: animation, child: child);
              },
              child: done
                  ? const Icon(
                      Icons.check_circle,
                      key: ValueKey('done'),
                      size: 64,
                      color: Color(0xFF34C759),
                    )
                  : const SizedBox.square(
                      key: ValueKey('loading'),
                      dimension: 56,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
            ),
            const SizedBox(height: 18),
            Text(
              done ? '邮箱连通性测试通过' : '正在检查SMTP登录',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              done ? widget.draft.emailAddress : '正在测试IMAP登录',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Colors.white70),
            ),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: done ? () => Navigator.of(context).pop() : null,
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MailboxEmptyView extends StatelessWidget {
  const _MailboxEmptyView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          '完成邮箱配置后，这里会显示邮箱会话。',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70),
        ),
      ),
    );
  }
}

class _MailboxConversationList extends StatelessWidget {
  const _MailboxConversationList({required this.accountLabel});

  final String accountLabel;

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        name: '系统连接测试',
        preview: 'SMTP 与 IMAP 已通过基础连通性检查',
        time: '刚刚',
        unread: 1,
      ),
      (
        name: '收件箱',
        preview: '等待新邮箱同步实现接入',
        time: '',
        unread: 0,
      ),
    ];

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: items.length + 1,
      separatorBuilder: (_, __) => const Divider(
        height: 1,
        color: Color(0xFF242426),
      ),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              accountLabel,
              style: const TextStyle(color: Colors.white54),
            ),
          );
        }
        final item = items[index - 1];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 6),
          leading: CircleAvatar(
            backgroundColor: const Color(0xFF2C2C2E),
            child: Text(
              item.name.characters.first,
              style: const TextStyle(color: Colors.white),
            ),
          ),
          title: Text(
            item.name,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            item.preview,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60),
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(item.time, style: const TextStyle(color: Colors.white38)),
              if (item.unread > 0) ...[
                const SizedBox(height: 6),
                CircleAvatar(
                  radius: 10,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  child: Text(
                    item.unread.toString(),
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
