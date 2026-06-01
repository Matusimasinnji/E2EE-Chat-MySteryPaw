import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../data/mailbox_package.dart';
import '../data/mailbox_settings.dart';

class MailboxContactsPage extends ConsumerWidget {
  const MailboxContactsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    final contacts = userId == null
        ? const AsyncValue<List<MailboxContact>>.data([])
        : ref.watch(mailboxContactsProvider(userId));
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('邮箱模式联系人'),
        actions: [
          IconButton(
            tooltip: '添加邮箱模式联系人',
            onPressed: userId == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const MailboxContactEditorPage(),
                    )),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: contacts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (items) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            if (items.isEmpty)
              const _DarkTile(
                icon: Icons.alternate_email,
                title: '还没有邮箱联系人',
                subtitle: '点击右上角 + 添加联系人。',
              )
            else
              for (final contact in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _DarkTile(
                    icon: Icons.person_outline,
                    title: contact.displayName,
                    subtitle:
                        '${contact.emailAddresses.join('，')}\n${contact.sendPreference.label}',
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) =>
                          MailboxContactEditorPage(contact: contact),
                    )),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class MailboxContactEditorPage extends ConsumerStatefulWidget {
  const MailboxContactEditorPage({super.key, this.contact});

  final MailboxContact? contact;

  @override
  ConsumerState<MailboxContactEditorPage> createState() =>
      _MailboxContactEditorPageState();
}

class _MailboxContactEditorPageState
    extends ConsumerState<MailboxContactEditorPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _emailsController;
  MailboxContactSendPreference _preference =
      MailboxContactSendPreference.random;
  String? _preferredEmail;
  String? _publicKeyJson;
  String? _publicKeyFingerprint;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final contact = widget.contact;
    _nameController = TextEditingController(text: contact?.displayName ?? '');
    _emailsController = TextEditingController(
      text: contact?.emailAddresses.join('\n') ?? '',
    );
    _preference =
        contact?.sendPreference ?? MailboxContactSendPreference.random;
    _preferredEmail = contact?.preferredEmail;
    _publicKeyJson = contact?.publicKeyPackageJson;
    _publicKeyFingerprint = contact?.publicKeyFingerprint;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailsController.dispose();
    super.dispose();
  }

  List<String> get _emails {
    return _emailsController.text
        .split(RegExp(r'[\s,;，；]+'))
        .map((item) => item.trim())
        .where((item) => item.contains('@'))
        .toSet()
        .toList(growable: false);
  }

  Future<void> _save() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final name = _nameController.text.trim();
    final emails = _emails;
    if (name.isEmpty || emails.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写名称和至少一个邮箱地址')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = widget.contact?.id ??
          'mail_contact_${now}_${Random.secure().nextInt(99999)}';
      final fixedEmail = emails.contains(_preferredEmail)
          ? _preferredEmail
          : emails.isEmpty
              ? null
              : emails.first;
      final contact = MailboxContact(
        id: id,
        displayName: name,
        emailAddresses: emails,
        sendPreference: _preference,
        preferredEmail: fixedEmail,
        publicKeyPackageJson: _publicKeyJson,
        publicKeyFingerprint: _publicKeyFingerprint,
        createdAt: widget.contact?.createdAt ?? now,
        updatedAt: now,
      );
      await ref.read(mailboxSettingsProvider).upsertContact(userId, contact);
      await _ensureLocalConversation(userId, contact);
      ref.invalidate(mailboxContactsProvider(userId));
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _ensureLocalConversation(
    String userId,
    MailboxContact contact,
  ) async {
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversations = [...await cache.readConversations(userId)];
    final conversationId = 'mailcontact_${contact.id}';
    final index = conversations.indexWhere((item) => item.id == conversationId);
    final summary = ConversationSummary(
      id: conversationId,
      title: contact.displayName,
      createdByUserId: userId,
      kind: 'mailbox',
      updatedAt: DateTime.now(),
    );
    if (index >= 0) {
      conversations[index] = summary;
    } else {
      conversations.add(summary);
    }
    await cache.writeConversations(userId, conversations);
  }

  Future<void> _importPublicKey(String text) async {
    final parsed =
        ref.read(mailboxPackageServiceProvider).parsePublicKeyPackage(
              text.trim(),
            );
    setState(() {
      _publicKeyJson = parsed.rawJson;
      _publicKeyFingerprint = parsed.publicFingerprint;
      if (_nameController.text.trim().isEmpty &&
          parsed.displayName.trim().isNotEmpty) {
        _nameController.text = parsed.displayName.trim();
      }
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('公钥包已导入')),
      );
    }
  }

  Future<void> _showImportSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.content_paste, color: Colors.white),
              title: const Text('粘贴公钥', style: TextStyle(color: Colors.white)),
              onTap: () async {
                Navigator.of(context).pop();
                await _pastePublicKey();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file, color: Colors.white),
              title: const Text('选择文件', style: TextStyle(color: Colors.white)),
              onTap: () async {
                Navigator.of(context).pop();
                final picked = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  withData: true,
                  allowedExtensions: const ['e2eepub', 'json', 'txt'],
                );
                final bytes = picked?.files.single.bytes;
                if (bytes == null) return;
                await _importPublicKey(utf8.decode(bytes));
              },
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner, color: Colors.white),
              title: const Text('扫描二维码', style: TextStyle(color: Colors.white)),
              onTap: () async {
                Navigator.of(context).pop();
                final scanned = await Navigator.of(context).push<String>(
                  MaterialPageRoute(builder: (_) => const _PublicKeyScanPage()),
                );
                if (scanned != null) await _importPublicKey(scanned);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pastePublicKey() async {
    final controller = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    controller.text = clip?.text ?? '';
    final text = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('粘贴公钥包'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 6,
              maxLines: 10,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '粘贴 .e2eepub / JSON 内容',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('导入'),
            ),
          ],
        ),
      ),
    );
    if (text != null && text.trim().isNotEmpty) {
      await _importPublicKey(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final emails = _emails;
    if (!emails.contains(_preferredEmail)) {
      _preferredEmail = emails.isEmpty ? null : emails.first;
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.contact == null ? '添加邮箱联系人' : '邮箱联系人设置'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _DarkPanel(
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: '联系人名称'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailsController,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: '来自他的邮箱地址',
                  hintText: '每行一个邮箱地址',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<MailboxContactSendPreference>(
                initialValue: _preference,
                decoration: const InputDecoration(labelText: '发件偏好'),
                items: [
                  for (final item in MailboxContactSendPreference.values)
                    DropdownMenuItem(value: item, child: Text(item.label)),
                ],
                onChanged: (value) =>
                    setState(() => _preference = value ?? _preference),
              ),
              if (_preference == MailboxContactSendPreference.fixed) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _preferredEmail,
                  decoration: const InputDecoration(labelText: '指定邮箱'),
                  items: [
                    for (final email in emails)
                      DropdownMenuItem(value: email, child: Text(email)),
                  ],
                  onChanged: (value) => setState(() => _preferredEmail = value),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _DarkPanel(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('联系人公钥'),
                subtitle: Text(_publicKeyFingerprint ?? '尚未导入公钥包'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _publicKeyJson == null
                    ? null
                    : () => _showPublicKeyDetail(_publicKeyJson!),
              ),
              FilledButton.tonalIcon(
                onPressed: _showImportSheet,
                icon: const Icon(Icons.key_outlined),
                label: const Text('导入对方公钥包'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showPublicKeyDetail(String json) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(json),
      ),
    );
  }
}

class _PublicKeyScanPage extends StatelessWidget {
  const _PublicKeyScanPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('扫描公钥二维码')),
      body: MobileScanner(
        onDetect: (capture) {
          final value =
              capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
          if (value != null && value.isNotEmpty) {
            Navigator.of(context).pop(value);
          }
        },
      ),
    );
  }
}

class _DarkTile extends StatelessWidget {
  const _DarkTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF1C1C1E),
      child: ListTile(
        leading: Icon(icon, color: Colors.white),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.white70)),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}

class _DarkPanel extends StatelessWidget {
  const _DarkPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF1C1C1E),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: children),
      ),
    );
  }
}
