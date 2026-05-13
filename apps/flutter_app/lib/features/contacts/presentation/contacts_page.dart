import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../app/app_bottom_nav.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../security/message_crypto.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../keys/data/device_key_repository.dart';
import '../../keys/presentation/key_backup_helpers.dart';
import '../data/contact_repository.dart';

final contactsProvider = FutureProvider.autoDispose((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) {
    return Future.value(const <ContactEntry>[]);
  }
  return ref.watch(contactRepositoryProvider).list(userId);
});

class ContactsPage extends ConsumerWidget {
  const ContactsPage({super.key});

  Future<void> _showMyQr(BuildContext context, WidgetRef ref) {
    final contactCode = ref.read(sessionControllerProvider).user?.contactCode;
    if (contactCode == null || contactCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前账号还没有联络码')),
      );
      return Future.value();
    }
    final payload = jsonEncode({
      'kind': 'e2ee-contact-v1',
      'type': 'contactCode',
      'value': contactCode,
    });
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('我的二维码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: payload,
              version: QrVersions.auto,
              size: 240,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 12),
            SelectableText('联络码：$contactCode'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  Future<void> _addContact(BuildContext context, WidgetRef ref) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final contact = await showModalBottomSheet<UserSearchResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const _AddContactSheet(),
    );
    if (contact == null) return;
    await ref.read(contactRepositoryProvider).add(user.id, contact);
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加 ${contact.displayName}')),
      );
    }
  }

  Future<void> _removeContact(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('删除联系人'),
            content: Text('确定删除 ${contact.title} 吗？'),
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
        ) ??
        false;
    if (!confirmed) return;
    await ref.read(contactRepositoryProvider).remove(userId, contact.id);
    ref.invalidate(contactsProvider);
  }

  Future<void> _startChat(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    if (contact.conversationId != null) {
      context.push('/chats/${contact.conversationId}');
      return;
    }
    final currentUserId = ref.read(sessionControllerProvider).user?.id;
    final conversation = await ref
        .read(conversationRepositoryProvider)
        .createOneToOneConversation(
          UserSearchResult(
            id: contact.id,
            email: contact.email,
            displayName: contact.title,
            contactCode: contact.contactCode,
            isGuest: contact.isGuest,
          ),
        );
    if (currentUserId != null) {
      await ref
          .read(contactRepositoryProvider)
          .attachConversation(currentUserId, contact.id, conversation.id);
      ref.invalidate(contactsProvider);
    }
    if (context.mounted) {
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _createGroupFromContacts(
    BuildContext context,
    WidgetRef ref,
    List<ContactEntry> contacts,
  ) async {
    final conversation = await showModalBottomSheet<ConversationSummary>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _CreateGroupFromContactsSheet(contacts: contacts),
    );
    if (context.mounted && conversation != null) {
      context.push('/chats/${conversation.id}');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsProvider);
    final contactItems = contacts.valueOrNull ?? const <ContactEntry>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('联系人'),
        actions: [
          IconButton(
            tooltip: '创建群聊',
            onPressed: contactItems.length < 2
                ? null
                : () => _createGroupFromContacts(context, ref, contactItems),
            icon: const Icon(Icons.group_add_outlined),
          ),
          IconButton(
            tooltip: '我的二维码',
            onPressed: () => _showMyQr(context, ref),
            icon: const Icon(Icons.qr_code_2_outlined),
          ),
          IconButton(
            tooltip: '添加联系人',
            onPressed: () => _addContact(context, ref),
            icon: const Icon(Icons.person_add_alt_1_outlined),
          ),
        ],
      ),
      body: contacts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.contacts_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '还没有联系人',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '使用右上角添加联系人，或让对方扫描你的二维码。',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final contact = items[index];
              return Card(
                elevation: 0,
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(
                      contact.title.isEmpty
                          ? '?'
                          : contact.title.substring(0, 1).toUpperCase(),
                    ),
                  ),
                  title: Text(contact.title),
                  subtitle: Text(contact.contactCode == null
                      ? contact.email
                      : '${contact.email}\n联络码：${contact.contactCode}'),
                  isThreeLine: contact.contactCode != null,
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'chat') {
                        _startChat(context, ref, contact);
                      } else if (value == 'delete') {
                        _removeContact(context, ref, contact);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'chat', child: Text('发消息')),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
                  onTap: () => context.push(
                    '/contacts/${Uri.encodeComponent(contact.id)}',
                  ),
                ),
              );
            },
          );
        },
      ),
      bottomNavigationBar: const AppBottomNav(currentIndex: 1),
    );
  }
}

class _CreateGroupFromContactsSheet extends ConsumerStatefulWidget {
  const _CreateGroupFromContactsSheet({required this.contacts});

  final List<ContactEntry> contacts;

  @override
  ConsumerState<_CreateGroupFromContactsSheet> createState() =>
      _CreateGroupFromContactsSheetState();
}

class _CreateGroupFromContactsSheetState
    extends ConsumerState<_CreateGroupFromContactsSheet> {
  final _titleController = TextEditingController();
  final Set<String> _selected = <String>{};
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    if (_selected.length < 2) {
      setState(() => _error = '请至少选择 2 个联系人');
      return;
    }
    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final selectedContacts = widget.contacts
          .where((contact) => _selected.contains(contact.id))
          .toList(growable: false);
      final repository = ref.read(conversationRepositoryProvider);
      final fallbackTitle =
          selectedContacts.map((contact) => contact.title).join(', ');
      final rawTitle = _titleController.text.trim().isEmpty
          ? fallbackTitle
          : _titleController.text.trim();
      final conversation = await repository.createGroupConversation(
        title: rawTitle.length > 120 ? rawTitle.substring(0, 120) : rawTitle,
        memberUserIds: selectedContacts.map((contact) => contact.id).toList(),
      );
      final members = await repository.listMemberKeys(conversation.id);
      final localRecord = await ref.read(identityKeyManagerProvider).read();
      final senderDeviceId = localRecord?.serverDeviceId;
      final currentUserId = ref.read(sessionControllerProvider).user?.id;
      if (senderDeviceId == null ||
          senderDeviceId.isEmpty ||
          currentUserId == null) {
        throw const AppError('请先上传本设备公钥');
      }
      final crypto = MessageCryptoService(
        identityKeyManager: ref.read(identityKeyManagerProvider),
        groupKeyStore: ref.read(groupKeyStoreProvider),
      );
      final nextKeyVersion = (conversation.currentKeyVersion ?? 1) + 1;
      final envelopes = await crypto.createGroupKeyEnvelopes(
        conversationId: conversation.id,
        keyVersion: nextKeyVersion,
        senderUserId: currentUserId,
        members: members,
      );
      await repository.createGroupKeyVersion(
        conversationId: conversation.id,
        keyVersion: nextKeyVersion,
        senderDeviceId: senderDeviceId,
        reason: 'security_rotation',
        keyEnvelopes: envelopes,
      );
      if (mounted) {
        Navigator.of(context).pop(conversation);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('创建群聊', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: '群名称（可选）',
                prefixIcon: Icon(Icons.groups_outlined),
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.contacts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final contact = widget.contacts[index];
                  final selected = _selected.contains(contact.id);
                  return CheckboxListTile(
                    value: selected,
                    title: Text(contact.title),
                    subtitle: Text(contact.email),
                    onChanged: _creating
                        ? null
                        : (value) {
                            setState(() {
                              if (value == true) {
                                _selected.add(contact.id);
                              } else {
                                _selected.remove(contact.id);
                              }
                            });
                          },
                  );
                },
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _creating ? null : _createGroup,
              icon: _creating
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.group_add_outlined),
              label: Text('创建群聊（${_selected.length + 1}人）'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddContactSheet extends ConsumerStatefulWidget {
  const _AddContactSheet();

  @override
  ConsumerState<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends ConsumerState<_AddContactSheet> {
  final _controller = TextEditingController();
  bool _searching = false;
  String? _error;
  UserSearchResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ({String kind, String value})? _parseContactQr(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> &&
          decoded['kind'] == 'e2ee-contact-v1') {
        final type = decoded['type']?.toString();
        final value = decoded['value']?.toString().trim();
        if (value == null || value.isEmpty) return null;
        if (type == 'email') return (kind: 'email', value: value);
        if (type == 'contactCode') return (kind: 'contactCode', value: value);
      }
    } catch (_) {}
    return null;
  }

  String? _firstQrValue(BarcodeCapture? capture) {
    if (capture == null) return null;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  Future<void> _resolve({String? kind, String? value}) async {
    final raw = value ?? _controller.text.trim();
    if (raw.length < 3) {
      setState(() => _error = '请输入至少 3 个字符');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final resolved =
          await ref.read(conversationRepositoryProvider).resolveUser(
                kind: kind ?? (raw.contains('@') ? 'email' : 'contactCode'),
                value: raw,
              );
      if (mounted) {
        setState(() {
          _controller.text = raw;
          _result = resolved;
        });
      }
    } on AppError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _scan() async {
    final scanController = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      formats: const [BarcodeFormat.qrCode],
    );
    var handled = false;
    try {
      final raw = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => SafeArea(
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: SizedBox(
              height: 520,
              child: Stack(
                children: [
                  MobileScanner(
                    controller: scanController,
                    onDetect: (capture) async {
                      if (handled) return;
                      final value = _firstQrValue(capture);
                      if (value == null) return;
                      handled = true;
                      await scanController.stop();
                      if (context.mounted) Navigator.of(context).pop(value);
                    },
                  ),
                  Positioned(
                    left: 16,
                    right: 8,
                    top: 8,
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '扫描联系人二维码',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (raw == null) return;
      final parsed = _parseContactQr(raw);
      if (parsed == null) {
        setState(() => _error = '二维码不是有效的联系人二维码');
        return;
      }
      await _resolve(kind: parsed.kind, value: parsed.value);
    } finally {
      await scanController.dispose();
    }
  }

  Future<void> _pickImage() async {
    final picked = await KeyBackupFileHelper.pickImageFromGallery();
    if (picked == null) return;
    final scanController = MobileScannerController(
      autoStart: false,
      formats: const [BarcodeFormat.qrCode],
    );
    try {
      final capture = await scanController.analyzeImage(picked.path);
      final raw = _firstQrValue(capture);
      final parsed = raw == null ? null : _parseContactQr(raw);
      if (parsed == null) {
        setState(() => _error = '未识别到有效的联系人二维码');
        return;
      }
      await _resolve(kind: parsed.kind, value: parsed.value);
    } finally {
      await scanController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('添加联系人', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                labelText: '联络码或 email',
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: (_) => _resolve(),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _searching ? null : _scan,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('扫码'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _searching ? null : _pickImage,
                    icon: const Icon(Icons.photo_library),
                    label: const Text('相册'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _searching ? null : _resolve,
              icon: _searching
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.person_search_outlined),
              label: const Text('查找联系人'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(_result!.displayName),
                  subtitle: Text(_result!.contactCode == null
                      ? _result!.email
                      : '${_result!.email}\n联络码：${_result!.contactCode}'),
                  isThreeLine: _result!.contactCode != null,
                  trailing: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_result),
                    child: const Text('添加'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
