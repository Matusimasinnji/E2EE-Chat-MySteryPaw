import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/mailbox_package.dart';
import '../data/mailbox_settings.dart';
import '../data/mailbox_transport.dart';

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
                    trailing: IconButton(
                      tooltip: '开启聊天',
                      onPressed: () =>
                          context.push('/email/contact-chat', extra: contact),
                      icon: const Icon(Icons.chat_bubble_outline),
                    ),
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
        remark: widget.contact?.remark,
        blocked: widget.contact?.blocked ?? false,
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
    final conversationId = _mailboxContactConversationId(contact);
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
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _saving ? null : _startChat,
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('开启聊天'),
          ),
        ],
      ),
    );
  }

  Future<void> _startChat() async {
    final contact = await _saveForChat();
    if (!mounted || contact == null) return;
    context.push('/email/contact-chat', extra: contact);
  }

  Future<MailboxContact?> _saveForChat() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return null;
    final name = _nameController.text.trim();
    final emails = _emails;
    if (name.isEmpty || emails.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写名称和至少一个邮箱地址')),
      );
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = widget.contact?.id ??
        'mail_contact_${now}_${Random.secure().nextInt(99999)}';
    final contact = MailboxContact(
      id: id,
      displayName: name,
      emailAddresses: emails,
      sendPreference: _preference,
      preferredEmail:
          emails.contains(_preferredEmail) ? _preferredEmail : emails.first,
      remark: widget.contact?.remark,
      blocked: widget.contact?.blocked ?? false,
      publicKeyPackageJson: _publicKeyJson,
      publicKeyFingerprint: _publicKeyFingerprint,
      createdAt: widget.contact?.createdAt ?? now,
      updatedAt: now,
    );
    await ref.read(mailboxSettingsProvider).upsertContact(userId, contact);
    await _ensureLocalConversation(userId, contact);
    ref.invalidate(mailboxContactsProvider(userId));
    return contact;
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

class MailboxContactChatPage extends ConsumerStatefulWidget {
  const MailboxContactChatPage({super.key, required this.contact});

  final MailboxContact contact;

  @override
  ConsumerState<MailboxContactChatPage> createState() =>
      _MailboxContactChatPageState();
}

class _MailboxContactChatPageState
    extends ConsumerState<MailboxContactChatPage> {
  final _controller = TextEditingController();
  final _messages = <_MailboxLocalMessage>[];
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLocalMessages());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadLocalMessages() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(widget.contact);
    final messages = await cache.readMessages(userId, conversationId);
    final plaintext = await cache.readPlaintextIndex(userId, conversationId);
    if (!mounted) return;
    final sortedMessages = [...messages]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    setState(() {
      _messages
        ..clear()
        ..addAll(
          sortedMessages.map(
            (message) => _MailboxLocalMessage(
              text: plaintext[message.id] ??
                  _localPlaintextFromHeader(message.headerJson) ??
                  '未成功解密',
              isMine: message.senderUserId == userId,
            ),
          ),
        );
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final account =
        await ref.read(mailboxSettingsProvider).defaultAccount(user.id);
    if (account == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先配置邮箱账号')),
        );
      }
      return;
    }
    final to = _pickRecipient();
    if (to == null) return;
    setState(() => _sending = true);
    try {
      final record = await ref.read(identityKeyRecordProvider.future);
      final compose =
          await ref.read(mailboxSettingsProvider).readComposeSettings(user.id);
      final publicKeyPackage = record == null
          ? null
          : ref.read(mailboxPackageServiceProvider).buildPublicKeyPackage(
                user: user,
                record: record,
              );
      final package =
          await ref.read(mailboxPackageServiceProvider).buildChatMessagePackage(
                message: text,
                sender: account.emailAddress,
                sequence: _messages.length + 1,
                senderPublicKeyPackageJson: publicKeyPackage,
              );
      await const MailboxTransport().send(
        account: account,
        to: to,
        subject: compose.subject,
        body: compose.body,
        attachment: MailboxAttachment(
          fileName:
              '${package.packageId}${MailboxPackageService.attachmentExtension}',
          contentType: MailboxPackageService.attachmentContentType,
          bytes: package.bytes,
        ),
      );
      await _writeLocalSentMessage(user.id, text);
      setState(() {
        _messages.add(_MailboxLocalMessage(text: text, isMine: true));
        _controller.clear();
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('发送失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _writeLocalSentMessage(String userId, String text) async {
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(widget.contact);
    final conversations = [...await cache.readConversations(userId)];
    final title = widget.contact.remark?.isNotEmpty == true
        ? widget.contact.remark!
        : widget.contact.displayName;
    final now = DateTime.now();
    final summary = ConversationSummary(
      id: conversationId,
      title: title,
      createdByUserId: userId,
      kind: 'mailbox',
      updatedAt: now,
    );
    final index = conversations.indexWhere((item) => item.id == conversationId);
    if (index >= 0) {
      conversations[index] = summary;
    } else {
      conversations.add(summary);
    }
    await cache.writeConversations(userId, conversations);
    final messageId = 'mailcontact_msg_${now.microsecondsSinceEpoch}';
    final messages = [
      ...await cache.readMessages(userId, conversationId),
      CiphertextMessage(
        id: messageId,
        conversationId: conversationId,
        senderUserId: userId,
        senderDeviceId: 'mailbox-local-sent',
        ciphertext: 'mailbox-local-sent',
        nonce: '',
        headerJson: jsonEncode({
          'source': 'mailboxContactLocalSent',
          'contactId': widget.contact.id,
          'localPlaintext': text,
        }),
        createdAt: now,
      ),
    ];
    await cache.writeMessages(userId, conversationId, messages);
    await cache.writePlaintext(userId, conversationId, messageId, text);
  }

  String? _pickRecipient() {
    final emails = widget.contact.emailAddresses;
    if (emails.isEmpty) return null;
    if (widget.contact.sendPreference == MailboxContactSendPreference.fixed &&
        widget.contact.preferredEmail != null &&
        emails.contains(widget.contact.preferredEmail)) {
      return widget.contact.preferredEmail;
    }
    return emails[Random.secure().nextInt(emails.length)];
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.contact.remark?.isNotEmpty == true
        ? widget.contact.remark!
        : widget.contact.displayName;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                return Align(
                  alignment: message.isMine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: SelectableText(message.text),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: '输入邮件内容',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(22)),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton.filled(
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
      ),
    );
  }
}

String _mailboxContactConversationId(MailboxContact contact) {
  return 'mailcontact_${contact.id}';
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

class _MailboxLocalMessage {
  const _MailboxLocalMessage({required this.text, required this.isMine});

  final String text;
  final bool isMine;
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
