import 'dart:async';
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
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.content_paste),
              title: const Text('粘贴公钥'),
              onTap: () async {
                Navigator.of(context).pop();
                await _pastePublicKey();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('选择文件'),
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
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('扫描二维码'),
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
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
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
  final _selectedMessageIds = <String>{};
  late MailboxContact _contact;
  Timer? _pollTimer;
  bool _loadingMessages = false;
  bool _fetchingInbox = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _contact = widget.contact;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLocalMessages());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadLocalMessages(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadLocalMessages() async {
    if (_loadingMessages) return;
    _loadingMessages = true;
    try {
      final userId = ref.read(sessionControllerProvider).user?.id;
      if (userId == null) return;
      final cache = ref.read(conversationCacheRepositoryProvider);
      final conversationId = _mailboxContactConversationId(_contact);
      final messages = await cache.readMessages(userId, conversationId);
      final plaintext = await cache.readPlaintextIndex(userId, conversationId);
      if (!mounted) return;
      final localMessages = messages.map(
        (message) {
          final header = _localMessageHeader(message.headerJson);
          return _MailboxLocalMessage(
            id: message.id,
            text: plaintext[message.id] ?? header.localPlaintext ?? '未成功解密',
            isMine: message.senderUserId == userId,
            createdAt: message.createdAt,
            from: header.from,
            to: header.to,
            keyFingerprint: header.keyFingerprint,
            packageId: header.packageId,
            fileType: header.fileType,
          );
        },
      ).toList();
      localMessages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      setState(() {
        _messages
          ..clear()
          ..addAll(localMessages);
      });
      if (_messages.isEmpty && localMessages.isEmpty) {
        setState(() => _fetchingInbox = true);
      }
      final inboxMessages = await _loadInboxMessages(userId);
      if (!mounted) return;
      setState(() => _fetchingInbox = false);
      final merged = [...localMessages, ...inboxMessages]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      setState(() {
        _messages
          ..clear()
          ..addAll(merged);
      });
    } finally {
      if (mounted && _fetchingInbox) {
        setState(() => _fetchingInbox = false);
      }
      _loadingMessages = false;
    }
  }

  Future<List<_MailboxLocalMessage>> _loadInboxMessages(String userId) async {
    try {
      final settings = ref.read(mailboxSettingsProvider);
      final account = await settings.defaultAccount(userId);
      if (account == null) return const [];
      final contactEmails =
          _contact.emailAddresses.map((email) => email.toLowerCase()).toSet();
      final cached = await settings.readCachedMessages(userId);
      final seen = await settings.readSeenMessageIds(userId);
      final nextById = <String, MailboxMessage>{
        for (final message in cached) message.id: message,
      };
      final recent =
          await const MailboxTransport().fetchRecent(account, limit: 50);
      var cacheChanged = false;
      for (final message in recent) {
        if (seen.add(message.id)) {
          nextById[message.id] = message;
          cacheChanged = true;
        }
      }
      if (cacheChanged) {
        await settings.writeSeenMessageIds(userId, seen);
        await settings.writeCachedMessages(userId, nextById.values.toList());
      }
      final result = <_MailboxLocalMessage>[];
      for (final message in nextById.values) {
        final sender = _extractEmail(message.from).toLowerCase();
        if (!contactEmails.contains(sender)) continue;
        final parsed = await _tryParseMessagePackage(message);
        if (parsed == null) continue;
        await _savePendingPublicKeyIfPresent(userId, parsed);
        result.add(
          _MailboxLocalMessage(
            id: 'inbox_${message.id}',
            text:
                parsed.fileType == 'keyTransfer' ? '?????????' : parsed.message,
            isMine: false,
            createdAt: parsed.generatedAt,
            from: message.from,
            to: message.to,
            keyFingerprint: _contact.publicKeyFingerprint ??
                _contact.pendingPublicKeyFingerprint,
            packageId: parsed.packageId,
            fileType: parsed.fileType,
            remoteOnly: true,
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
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
    if (!await _ensureKeyBeforeChat(user, account)) {
      return;
    }
    final to = _pickRecipient();
    if (to == null) return;
    setState(() => _sending = true);
    try {
      final material =
          await ref.read(identityKeyManagerProvider).readMaterial();
      final compose =
          await ref.read(mailboxSettingsProvider).readComposeSettings(user.id);
      final recipientPublicKey = _contact.publicKeyPackageJson;
      if (material == null ||
          recipientPublicKey == null ||
          recipientPublicKey.trim().isEmpty) {
        throw StateError('Missing local private key or recipient public key.');
      }
      final publicKeyPackage =
          ref.read(mailboxPackageServiceProvider).buildPublicKeyPackage(
                user: user,
                record: material.record,
              );
      final package =
          await ref.read(mailboxPackageServiceProvider).buildChatMessagePackage(
                message: text,
                sender: account.emailAddress,
                sequence: _messages.length + 1,
                recipientPublicKeyPackageJson: recipientPublicKey,
                senderKeyMaterial: material,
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
      await _writeLocalSentMessage(
        user.id,
        text,
        from: account.emailAddress,
        to: to,
        keyFingerprint: _contact.publicKeyFingerprint,
        packageId: package.packageId,
      );
      setState(() {
        _messages.add(_MailboxLocalMessage(
          id: 'mailcontact_local_${DateTime.now().microsecondsSinceEpoch}',
          text: text,
          isMine: true,
          createdAt: DateTime.now(),
          from: account.emailAddress,
          to: to,
          keyFingerprint: _contact.publicKeyFingerprint,
          packageId: package.packageId,
          fileType: 'chatMessage',
        ));
        _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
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

  Future<void> _writeLocalSentMessage(
    String userId,
    String text, {
    required String from,
    required String to,
    String? keyFingerprint,
    String? packageId,
  }) async {
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(_contact);
    final conversations = [...await cache.readConversations(userId)];
    final title = _contactTitle(_contact);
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
          'contactId': _contact.id,
          'localPlaintext': text,
          'from': from,
          'to': to,
          'keyFingerprint': keyFingerprint,
          'packageId': packageId,
          'fileType': 'chatMessage',
        }),
        createdAt: now,
      ),
    ];
    await cache.writeMessages(userId, conversationId, messages);
    await cache.writePlaintext(userId, conversationId, messageId, text);
  }

  Future<MailboxPackageParseResult?> _tryParseMessagePackage(
    MailboxMessage message,
  ) async {
    for (final attachment in message.attachments) {
      if (!attachment.fileName
              .endsWith(MailboxPackageService.attachmentExtension) &&
          attachment.contentType !=
              MailboxPackageService.attachmentContentType) {
        continue;
      }
      try {
        return await ref
            .read(mailboxPackageServiceProvider)
            .parse(attachment.bytes);
      } catch (_) {
        // Try the next attachment.
      }
    }
    return null;
  }

  Future<void> _savePendingPublicKeyIfPresent(
    String userId,
    MailboxPackageParseResult parsed,
  ) async {
    final raw = parsed.senderPublicKeyPackageJson;
    if (raw == null || raw.trim().isEmpty) return;
    final publicKey =
        ref.read(mailboxPackageServiceProvider).parsePublicKeyPackage(raw);
    final localRecord = await ref.read(identityKeyRecordProvider.future);
    if (localRecord?.fingerprint == publicKey.publicFingerprint) return;
    if (_contact.publicKeyFingerprint == publicKey.publicFingerprint ||
        _contact.pendingPublicKeyFingerprint == publicKey.publicFingerprint) {
      return;
    }
    final updated = _contact.copyWith(
      pendingPublicKeyPackageJson: publicKey.rawJson,
      pendingPublicKeyFingerprint: publicKey.publicFingerprint,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(mailboxSettingsProvider).upsertContact(userId, updated);
    ref.invalidate(mailboxContactsProvider(userId));
    if (mounted) setState(() => _contact = updated);
  }

  Future<bool> _ensureKeyBeforeChat(
    dynamic user,
    MailboxAccount account,
  ) async {
    if (_contact.publicKeyPackageJson?.trim().isNotEmpty == true) {
      return true;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('需要对方公钥', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text(
                '此邮箱联系人还没有保存公钥。首次交流前需要先导入对方公钥，或主动发送你的公钥给对方。',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop('import'),
                icon: const Icon(Icons.key_outlined),
                label: const Text('导入对方公钥'),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => Navigator.of(context).pop('sendMine'),
                icon: const Icon(Icons.outgoing_mail),
                label: const Text('先发送我的公钥'),
              ),
            ],
          ),
        ),
      ),
    );
    if (action == 'import') {
      if (!mounted) return false;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MailboxContactEditorPage(contact: _contact),
        ),
      );
      final updated = await _reloadContact(user.id.toString());
      return updated?.publicKeyPackageJson?.trim().isNotEmpty == true;
    }
    if (action == 'sendMine') {
      await _sendMyPublicKey(user, account);
    }
    return false;
  }

  Future<MailboxContact?> _reloadContact(String userId) async {
    final contacts =
        await ref.read(mailboxSettingsProvider).listContacts(userId);
    for (final item in contacts) {
      if (item.id == _contact.id) {
        if (mounted) setState(() => _contact = item);
        return item;
      }
    }
    return null;
  }

  Future<void> _sendMyPublicKey(dynamic user, MailboxAccount account) async {
    final material = await ref.read(identityKeyManagerProvider).readMaterial();
    final to = _pickRecipient();
    final recipientPublicKey = _contact.publicKeyPackageJson;
    if (material == null ||
        to == null ||
        recipientPublicKey == null ||
        recipientPublicKey.trim().isEmpty) {
      return;
    }
    final publicKeyPackage = ref
        .read(mailboxPackageServiceProvider)
        .buildPublicKeyPackage(user: user, record: material.record);
    final package =
        await ref.read(mailboxPackageServiceProvider).buildKeyTransferPackage(
              sender: account.emailAddress,
              senderPublicKeyPackageJson: publicKeyPackage,
              recipientPublicKeyPackageJson: recipientPublicKey,
              senderKeyMaterial: material,
            );
    await const MailboxTransport().send(
      account: account,
      to: to,
      subject: '这是一封使用邮件发送的E2EE密钥交换消息',
      body: '请使用支持此格式的客户端打开附件中的密钥传输包。',
      attachment: MailboxAttachment(
        fileName:
            '${package.packageId}${MailboxPackageService.attachmentExtension}',
        contentType: MailboxPackageService.attachmentContentType,
        bytes: package.bytes,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已发送你的公钥，等待对方回传公钥后再开始交流')),
      );
    }
  }

  Future<void> _acceptPendingPublicKey() async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null ||
        _contact.pendingPublicKeyPackageJson?.trim().isNotEmpty != true) {
      return;
    }
    final account =
        await ref.read(mailboxSettingsProvider).defaultAccount(user.id);
    if (account == null) return;
    final updated = _contact.copyWith(
      publicKeyPackageJson: _contact.pendingPublicKeyPackageJson,
      publicKeyFingerprint: _contact.pendingPublicKeyFingerprint,
      clearPendingPublicKey: true,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(mailboxSettingsProvider).upsertContact(user.id, updated);
    ref.invalidate(mailboxContactsProvider(user.id));
    if (!mounted) return;
    setState(() => _contact = updated);
    await _sendMyPublicKey(user, account);
  }

  String? _pickRecipient() {
    final emails = _contact.emailAddresses;
    if (emails.isEmpty) return null;
    if (_contact.sendPreference == MailboxContactSendPreference.fixed &&
        _contact.preferredEmail != null &&
        emails.contains(_contact.preferredEmail)) {
      return _contact.preferredEmail;
    }
    return emails[Random.secure().nextInt(emails.length)];
  }

  Future<void> _openChatSettings() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => _MailboxContactChatSettingsSheet(
        contact: _contact,
        onContactUpdated: (contact) {
          setState(() => _contact = contact);
          _updateLocalConversationTitle(contact);
        },
      ),
    );
  }

  Future<void> _updateLocalConversationTitle(MailboxContact contact) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(contact);
    final conversations = [...await cache.readConversations(userId)];
    final index = conversations.indexWhere((item) => item.id == conversationId);
    if (index < 0) return;
    conversations[index] = ConversationSummary(
      id: conversations[index].id,
      title: _contactTitle(contact),
      createdByUserId: conversations[index].createdByUserId,
      kind: conversations[index].kind,
      updatedAt: DateTime.now(),
    );
    await cache.writeConversations(userId, conversations);
  }

  void _toggleMessageSelection(String messageId) {
    setState(() {
      if (_selectedMessageIds.contains(messageId)) {
        _selectedMessageIds.remove(messageId);
      } else {
        _selectedMessageIds.add(messageId);
      }
    });
  }

  Future<void> _deleteSelectedMessages() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null || _selectedMessageIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除聊天记录'),
        content: Text('确定删除选中的 ${_selectedMessageIds.length} 条聊天记录吗？'),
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
    if (confirmed != true) return;
    final cache = ref.read(conversationCacheRepositoryProvider);
    final conversationId = _mailboxContactConversationId(_contact);
    final selected = {..._selectedMessageIds};
    final messages = await cache.readMessages(userId, conversationId);
    await cache.writeMessages(
      userId,
      conversationId,
      messages.where((message) => !selected.contains(message.id)).toList(),
    );
    for (final id in selected) {
      await cache.removePlaintext(userId, conversationId, id);
    }
    if (!mounted) return;
    setState(() {
      _messages.removeWhere((message) => selected.contains(message.id));
      _selectedMessageIds.clear();
    });
  }

  Future<void> _showMessageDetails(_MailboxLocalMessage message) {
    final rows = <(String, String)>[
      ('发送时间', message.createdAt.toLocal().toString()),
      ('发件邮箱', message.from ?? (message.isMine ? '本机' : '未知')),
      ('收件邮箱', message.to ?? '未知'),
      ('所用密钥', message.keyFingerprint ?? '未记录'),
      ('加密包 ID', message.packageId ?? message.id),
      ('文件类别', message.fileType ?? '未知'),
      ('来源', message.remoteOnly ? '邮箱收件箱' : '本地聊天缓存'),
    ];
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            Text('消息信息', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row.$1),
                subtitle: SelectableText(row.$2),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _contactTitle(_contact);
    final selecting = _selectedMessageIds.isNotEmpty;
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
      appBar: AppBar(
        backgroundColor: _mailboxBackground(context),
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        title: Text(selecting ? '已选择 ${_selectedMessageIds.length} 条' : title),
        actions: [
          if (selecting) ...[
            IconButton(
              tooltip: '取消选择',
              onPressed: () => setState(_selectedMessageIds.clear),
              icon: const Icon(Icons.close),
            ),
            IconButton(
              tooltip: '删除',
              onPressed: _deleteSelectedMessages,
              icon: const Icon(Icons.delete_outline),
            ),
          ] else
            IconButton(
              tooltip: '聊天设置',
              onPressed: _openChatSettings,
              icon: const Icon(Icons.tune_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_contact.pendingPublicKeyPackageJson?.trim().isNotEmpty == true)
            MaterialBanner(
              backgroundColor: Theme.of(context).colorScheme.surface,
              content: Text(
                '收到来自此联系人的公钥。是否接受并使用此公钥？',
                style:
                    TextStyle(color: Theme.of(context).colorScheme.onSurface),
              ),
              actions: [
                TextButton(
                  onPressed: _acceptPendingPublicKey,
                  child: const Text('接受并回发我的公钥'),
                ),
              ],
            ),
          if (_fetchingInbox)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在获取新邮件',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final selected = _selectedMessageIds.contains(message.id);
                return Align(
                  alignment: message.isMine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: GestureDetector(
                    onTap: _selectedMessageIds.isEmpty
                        ? null
                        : () => _toggleMessageSelection(message.id),
                    onDoubleTap: () => _toggleMessageSelection(message.id),
                    onLongPress: () => _showMessageDetails(message),
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? Theme.of(context).colorScheme.secondaryContainer
                            : Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(18),
                        border: selected
                            ? Border.all(
                                color: Theme.of(context).colorScheme.primary,
                              )
                            : null,
                      ),
                      child: SelectableText(message.text),
                    ),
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

class _MailboxContactChatSettingsSheet extends ConsumerWidget {
  const _MailboxContactChatSettingsSheet({
    required this.contact,
    required this.onContactUpdated,
  });

  final MailboxContact contact;
  final ValueChanged<MailboxContact> onContactUpdated;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    return SafeArea(
      top: false,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          Text('聊天设置', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _DarkPanel(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.drive_file_rename_outline),
                title: const Text('修改备注'),
                subtitle: Text(
                  contact.remark?.trim().isNotEmpty == true
                      ? contact.remark!
                      : '未设置',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: userId == null
                    ? null
                    : () => _editRemark(context, ref, userId),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.alternate_email),
                title: const Text('对方邮箱'),
                subtitle: Text(contact.emailAddresses.join('，')),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.send_outlined),
                title: const Text('发件偏好'),
                subtitle: Text(contact.sendPreference.label),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _DarkPanel(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('查看对方公钥'),
                subtitle: Text(contact.publicKeyFingerprint ?? '尚未导入公钥包'),
                trailing: contact.publicKeyPackageJson == null
                    ? null
                    : const Icon(Icons.chevron_right),
                onTap: contact.publicKeyPackageJson == null
                    ? null
                    : () => _showText(context, contact.publicKeyPackageJson!),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.manage_accounts_outlined),
                title: const Text('邮箱联系人设置'),
                subtitle: const Text('邮箱地址、公钥、发件偏好'),
                trailing: const Icon(Icons.chevron_right),
                onTap: userId == null
                    ? null
                    : () async {
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        await navigator.push(
                          MaterialPageRoute(
                            builder: (_) => MailboxContactEditorPage(
                              contact: contact,
                            ),
                          ),
                        );
                        final contacts = await ref
                            .read(mailboxSettingsProvider)
                            .listContacts(userId);
                        MailboxContact? updated;
                        for (final item in contacts) {
                          if (item.id == contact.id) {
                            updated = item;
                            break;
                          }
                        }
                        if (updated != null) {
                          onContactUpdated(updated);
                        }
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editRemark(
    BuildContext context,
    WidgetRef ref,
    String userId,
  ) async {
    final controller = TextEditingController(text: contact.remark ?? '');
    final remark = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改备注'),
        content: TextField(
          controller: controller,
          autofocus: true,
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
    final updated = contact.copyWith(
      remark: remark,
      displayName: remark.isEmpty ? contact.displayName : remark,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await ref.read(mailboxSettingsProvider).upsertContact(userId, updated);
    ref.invalidate(mailboxContactsProvider(userId));
    onContactUpdated(updated);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备注已更新')),
      );
      Navigator.of(context).pop();
    }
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

String _contactTitle(MailboxContact contact) {
  final remark = contact.remark?.trim();
  if (remark != null && remark.isNotEmpty) return remark;
  return contact.displayName;
}

String _mailboxContactConversationId(MailboxContact contact) {
  return 'mailcontact_${contact.id}';
}

_MailboxLocalMessageHeader _localMessageHeader(String headerJson) {
  try {
    final decoded = jsonDecode(headerJson);
    if (decoded is Map) {
      return _MailboxLocalMessageHeader(
        localPlaintext: decoded['localPlaintext']?.toString(),
        from: decoded['from']?.toString(),
        to: decoded['to']?.toString(),
        keyFingerprint: decoded['keyFingerprint']?.toString(),
        packageId: decoded['packageId']?.toString(),
        fileType: decoded['fileType']?.toString(),
      );
    }
  } catch (_) {
    return const _MailboxLocalMessageHeader();
  }
  return const _MailboxLocalMessageHeader();
}

class _MailboxLocalMessageHeader {
  const _MailboxLocalMessageHeader({
    this.localPlaintext,
    this.from,
    this.to,
    this.keyFingerprint,
    this.packageId,
    this.fileType,
  });

  final String? localPlaintext;
  final String? from;
  final String? to;
  final String? keyFingerprint;
  final String? packageId;
  final String? fileType;
}

class _MailboxLocalMessage {
  const _MailboxLocalMessage({
    required this.id,
    required this.text,
    required this.isMine,
    required this.createdAt,
    this.from,
    this.to,
    this.keyFingerprint,
    this.packageId,
    this.fileType,
    this.remoteOnly = false,
  });

  final String id;
  final String text;
  final bool isMine;
  final DateTime createdAt;
  final String? from;
  final String? to;
  final String? keyFingerprint;
  final String? packageId;
  final String? fileType;
  final bool remoteOnly;
}

class _PublicKeyScanPage extends StatelessWidget {
  const _PublicKeyScanPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _mailboxBackground(context),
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
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.surface,
      child: ListTile(
        leading: Icon(icon, color: colorScheme.onSurfaceVariant),
        title: Text(title, style: TextStyle(color: colorScheme.onSurface)),
        subtitle: Text(
          subtitle,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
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
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colorScheme.onSurface),
          child: IconTheme.merge(
            data: IconThemeData(color: colorScheme.onSurfaceVariant),
            child: Column(children: children),
          ),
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
