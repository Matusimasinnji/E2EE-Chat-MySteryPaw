import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../security/message_crypto.dart';
import '../../../security/safety_code.dart';
import '../../../security/safety_verification_store.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../conversations/data/conversation_repository.dart';
import '../../mailbox/presentation/mailbox_contact_page.dart';
import '../../keys/data/device_key_repository.dart';
import '../../keys/presentation/key_backup_helpers.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../data/contact_repository.dart';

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

  Future<void> _copyMyContactCode(BuildContext context, WidgetRef ref) async {
    final contactCode = ref.read(sessionControllerProvider).user?.contactCode;
    if (contactCode == null || contactCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前账号还没有联络码')),
      );
      return;
    }

    await Clipboard.setData(ClipboardData(text: contactCode));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('联络码已复制')),
      );
    }
  }

  Future<void> _addContact(
    BuildContext context,
    WidgetRef ref, {
    bool initialScan = false,
  }) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;

    final result = await showModalBottomSheet<
        ({UserSearchResult user, String kind, String value})>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _AddContactSheet(initialScan: initialScan),
    );
    if (result == null) return;

    await ref.read(contactRepositoryProvider).addEntry(
          user.id,
          ContactEntry.fromUser(result.user).copyWith(
            preferredContactKind: result.kind,
            preferredContactValue: result.value,
          ),
        );
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加 ${result.user.displayName}')),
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

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
    bool blocked,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;

    await ref.read(contactRepositoryProvider).setBlocked(
          userId,
          contact.id,
          blocked,
        );
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(blocked ? '已拉黑 ${contact.title}' : '已取消拉黑 ${contact.title}'),
        ),
      );
    }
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
            email: contact.effectiveEmail ?? contact.email,
            displayName: contact.title,
            contactCode: contact.effectiveContactCode,
            isGuest: contact.isGuest,
          ),
        );

    if (currentUserId != null) {
      await ref
          .read(contactRepositoryProvider)
          .attachConversation(currentUserId, contact.id, conversation.id);
      await ref
          .read(conversationLocalSettingsProvider)
          .writeRemark(currentUserId, conversation.id, contact.title);
      ref.invalidate(contactsProvider);
    }

    if (context.mounted) {
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _createGroupFromContacts(
    BuildContext context,
    List<ContactEntry> contacts, {
    bool initialTemporary = false,
  }) async {
    final conversation = await showModalBottomSheet<ConversationSummary>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _CreateGroupFromContactsSheet(
        contacts: contacts,
        initialTemporary: initialTemporary,
      ),
    );
    if (context.mounted && conversation != null) {
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _showContactSearch(
    BuildContext context,
    List<ContactEntry> contacts,
  ) async {
    final controller = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final keyword = controller.text.trim().toLowerCase();
          final results = keyword.isEmpty
              ? const <ContactEntry>[]
              : contacts
                  .where((contact) =>
                      contact.title.toLowerCase().contains(keyword) ||
                      (contact.effectiveEmail ?? '')
                          .toLowerCase()
                          .contains(keyword) ||
                      (contact.effectiveContactCode ?? '')
                          .toLowerCase()
                          .contains(keyword))
                  .toList(growable: false);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                16 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: '搜索联系人',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 360,
                    child: keyword.isEmpty
                        ? const Center(child: Text('输入关键词开始搜索'))
                        : results.isEmpty
                            ? const Center(child: Text('没有匹配的联系人'))
                            : ListView.separated(
                                itemCount: results.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final contact = results[index];
                                  return ListTile(
                                    leading:
                                        _ContactAvatar(name: contact.title),
                                    title: Text(contact.title),
                                    subtitle: Text(_contactSubtitle(contact)),
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      context.push(
                                        '/contacts/${Uri.encodeComponent(contact.id)}',
                                      );
                                    },
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
  }

  Future<void> _showContactActions(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('开始聊天'),
              onTap: () => Navigator.of(context).pop('chat'),
            ),
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('安全码'),
              onTap: () => Navigator.of(context).pop('safety_code'),
            ),
            ListTile(
              leading: Icon(
                contact.blocked
                    ? Icons.remove_circle_outline
                    : Icons.block_outlined,
              ),
              title: Text(contact.blocked ? '取消拉黑' : '拉黑'),
              onTap: () => Navigator.of(context).pop('block'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('删除联系人'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;

    switch (action) {
      case 'chat':
        await _startChat(context, ref, contact);
        break;
      case 'safety_code':
        await _showContactSafetyCode(context, ref, contact);
        break;
      case 'block':
        await _toggleBlock(context, ref, contact, !contact.blocked);
        break;
      case 'delete':
        await _removeContact(context, ref, contact);
        break;
    }
  }

  Future<void> _showContactSafetyCode(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final currentUserId = ref.read(sessionControllerProvider).user?.id;
    if (currentUserId == null) return;

    try {
      final myRecord = await ref.read(identityKeyRecordProvider.future);
      final peerDevices = await ref
          .read(conversationRepositoryProvider)
          .listPublicDeviceKeysForUser(contact.id);
      DevicePublicKeys? peerDevice;
      for (final device in peerDevices) {
        if (device.isActive && device.identityPublicKey.trim().isNotEmpty) {
          peerDevice = device;
          break;
        }
      }

      if (myRecord == null || peerDevice == null) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('缺少可校验的身份密钥')),
        );
        return;
      }
      final verifiedPeerDevice = peerDevice;

      final safetyCode = SafetyCode.generate(
        myUserId: currentUserId,
        peerUserId: contact.id,
        myIdentityPublicKey: myRecord.identityPublicKey,
        peerIdentityPublicKey: verifiedPeerDevice.identityPublicKey,
      );
      final store = SafetyVerificationStore();
      final status = await store.isStillVerified(
        myUserId: currentUserId,
        peerUserId: contact.id,
        peerKeyId: verifiedPeerDevice.keyId,
        peerFingerprint: verifiedPeerDevice.publicFingerprint,
        safetyCodeHash: safetyCode.rawHashHex,
      );

      if (!context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _ContactSafetyCodePage(
            peerName: contact.title,
            myFingerprint: myRecord.fingerprint,
            peerFingerprint: verifiedPeerDevice.publicFingerprint,
            safetyCode: safetyCode,
            status: status,
            onMarkVerified: () async {
              await store.write(
                myUserId: currentUserId,
                record: SafetyVerificationRecord(
                  peerUserId: contact.id,
                  peerKeyId: verifiedPeerDevice.keyId,
                  peerFingerprint: verifiedPeerDevice.publicFingerprint,
                  safetyCodeHash: safetyCode.rawHashHex,
                  verifiedAt: DateTime.now(),
                ),
              );
            },
            onClear: () => store.delete(
              myUserId: currentUserId,
              peerUserId: contact.id,
            ),
          ),
        ),
      );
    } on AppError catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法加载安全码：$error')),
      );
    }
  }

  Future<void> _showAddActions(
    BuildContext context,
    WidgetRef ref,
    List<ContactEntry> contacts,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('添加联系人')),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('扫描二维码'),
              onTap: () => Navigator.of(context).pop('scan_qr'),
            ),
            ListTile(
              leading: const Icon(Icons.person_search_outlined),
              title: const Text('输入联络码'),
              onTap: () => Navigator.of(context).pop('input_code'),
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_2_outlined),
              title: const Text('展示我的二维码'),
              onTap: () => Navigator.of(context).pop('my_qr'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('创建群聊'),
              onTap: () => Navigator.of(context).pop('create_group'),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('创建临时群组'),
              onTap: () => Navigator.of(context).pop('create_temporary_group'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;

    switch (action) {
      case 'scan_qr':
        await _addContact(context, ref, initialScan: true);
        break;
      case 'input_code':
        await _addContact(context, ref);
        break;
      case 'my_qr':
        await _showMyQr(context, ref);
        break;
      case 'create_group':
        if (contacts.length < 2) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('至少需要 2 位联系人才能创建群聊')),
          );
          return;
        }
        await _createGroupFromContacts(context, contacts);
        break;
      case 'create_temporary_group':
        await _createGroupFromContacts(
          context,
          contacts,
          initialTemporary: true,
        );
        break;
    }
  }

  static String _contactSubtitle(ContactEntry contact) {
    final contactCode = contact.effectiveContactCode?.trim();
    if (contactCode != null && contactCode.isNotEmpty) return contactCode;

    final email = contact.effectiveEmail?.trim();
    if (email != null && email.isNotEmpty) return email;
    return '暂无联络信息';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsProvider);
    final contactItems = contacts.valueOrNull ?? const <ContactEntry>[];
    final user = ref.watch(sessionControllerProvider).user;
    final mailModeEnabled = user == null
        ? false
        : ref.watch(mailModeEnabledProvider(user.id)).valueOrNull == true;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: const Text(
          '联系人',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '搜索联系人',
            onPressed: contactItems.isEmpty
                ? null
                : () => _showContactSearch(context, contactItems),
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: '添加联系人',
            onPressed: () => _showAddActions(context, ref, contactItems),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: contacts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (items) {
          final normalItems =
              items.where((item) => !item.blocked).toList(growable: false);
          final blockedItems =
              items.where((item) => item.blocked).toList(growable: false);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              SettingsGroup(
                title: '我的联络',
                children: [
                  SettingsRow(
                    title: '我的二维码',
                    subtitle: '展示给朋友扫码添加',
                    leading: const Icon(Icons.qr_code_2_outlined),
                    onTap: () => _showMyQr(context, ref),
                  ),
                  SettingsRow(
                    title: '复制联络码',
                    subtitle: user?.contactCode ?? '当前账号还没有联络码',
                    leading: const Icon(Icons.copy_outlined),
                    onTap: () => _copyMyContactCode(context, ref),
                  ),
                  if (mailModeEnabled)
                    SettingsRow(
                      title: '添加邮箱模式联系人',
                      subtitle: '创建邮箱聊天，设置邮箱、公钥和发件偏好',
                      leading: const Icon(Icons.alternate_email),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const MailboxContactsPage(),
                        ),
                      ),
                    ),
                ],
              ),
              if (normalItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 64),
                  child: Column(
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
                        '点击右上角 +，通过扫码或联络码添加联系人。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                )
              else
                SettingsGroup(
                  title: '联系人',
                  children: [
                    for (final contact in normalItems)
                      _ContactRow(
                        contact: contact,
                        subtitle: _contactSubtitle(contact),
                        onTap: () => context.push(
                          '/contacts/${Uri.encodeComponent(contact.id)}',
                        ),
                        onLongPress: () =>
                            _showContactActions(context, ref, contact),
                      ),
                  ],
                ),
              SettingsGroup(
                title: '黑名单',
                children: [
                  SettingsRow(
                    title: '已拉黑 ${blockedItems.length} 人',
                    subtitle: blockedItems.isEmpty
                        ? '暂无已拉黑联系人'
                        : blockedItems.map((item) => item.title).join('、'),
                    leading: const Icon(Icons.block_outlined),
                    onTap: blockedItems.isEmpty
                        ? null
                        : () => showModalBottomSheet<void>(
                              context: context,
                              showDragHandle: true,
                              builder: (context) => SafeArea(
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: blockedItems.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final contact = blockedItems[index];
                                    return ListTile(
                                      leading:
                                          _ContactAvatar(name: contact.title),
                                      title: Text(contact.title),
                                      subtitle: Text(_contactSubtitle(contact)),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () {
                                        Navigator.of(context).pop();
                                        context.push(
                                          '/contacts/${Uri.encodeComponent(contact.id)}',
                                        );
                                      },
                                      onLongPress: () async {
                                        Navigator.of(context).pop();
                                        await _showContactActions(
                                          context,
                                          ref,
                                          contact,
                                        );
                                      },
                                    );
                                  },
                                ),
                              ),
                            ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ContactSafetyCodePage extends StatefulWidget {
  const _ContactSafetyCodePage({
    required this.peerName,
    required this.myFingerprint,
    required this.peerFingerprint,
    required this.safetyCode,
    required this.status,
    required this.onMarkVerified,
    required this.onClear,
  });

  final String peerName;
  final String myFingerprint;
  final String peerFingerprint;
  final SafetyCode safetyCode;
  final SafetyVerificationStatus status;
  final Future<void> Function() onMarkVerified;
  final Future<void> Function() onClear;

  @override
  State<_ContactSafetyCodePage> createState() => _ContactSafetyCodePageState();
}

class _ContactSafetyCodePageState extends State<_ContactSafetyCodePage> {
  late SafetyVerificationStatus _status = widget.status;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('安全码')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: Icon(_statusIcon(_status)),
              title: Text(_statusTitle(_status)),
              subtitle: Text('联系人：${widget.peerName}'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                widget.safetyCode.displayCode,
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            child: Column(
              children: [
                ListTile(
                  title: const Text('我的指纹'),
                  subtitle: SelectableText(widget.myFingerprint),
                ),
                ListTile(
                  title: const Text('对方指纹'),
                  subtitle: SelectableText(widget.peerFingerprint),
                ),
                ListTile(
                  title: const Text('短指纹'),
                  subtitle: SelectableText(widget.safetyCode.shortFingerprint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await widget.onMarkVerified();
                    if (!mounted) return;
                    setState(() {
                      _status = SafetyVerificationStatus.verified;
                      _busy = false;
                    });
                  },
            icon: const Icon(Icons.verified_outlined),
            label: const Text('标记为已验证'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await widget.onClear();
                    if (!mounted) return;
                    setState(() {
                      _status = SafetyVerificationStatus.missing;
                      _busy = false;
                    });
                  },
            icon: const Icon(Icons.delete_outline),
            label: const Text('清除验证状态'),
          ),
        ],
      ),
    );
  }

  IconData _statusIcon(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => Icons.verified_user_outlined,
      SafetyVerificationStatus.changed => Icons.warning_amber_outlined,
      SafetyVerificationStatus.missing => Icons.info_outline,
    };
  }

  String _statusTitle(SafetyVerificationStatus status) {
    return switch (status) {
      SafetyVerificationStatus.verified => '已验证',
      SafetyVerificationStatus.changed => '安全码已更改，需要重新验证',
      SafetyVerificationStatus.missing => '未验证',
    };
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.contact,
    required this.subtitle,
    required this.onTap,
    required this.onLongPress,
  });

  final ContactEntry contact;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            _ContactAvatar(name: contact.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _ContactAvatar extends StatelessWidget {
  const _ContactAvatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final initial =
        name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return CircleAvatar(child: Text(initial));
  }
}

class _CreateGroupFromContactsSheet extends ConsumerStatefulWidget {
  const _CreateGroupFromContactsSheet({
    required this.contacts,
    this.initialTemporary = false,
  });

  final List<ContactEntry> contacts;
  final bool initialTemporary;

  @override
  ConsumerState<_CreateGroupFromContactsSheet> createState() =>
      _CreateGroupFromContactsSheetState();
}

class _CreateGroupFromContactsSheetState
    extends ConsumerState<_CreateGroupFromContactsSheet> {
  final _titleController = TextEditingController();
  final _maxMembersController = TextEditingController(text: '20');
  final Set<String> _selected = <String>{};
  late bool _temporary;
  bool _creating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _temporary = widget.initialTemporary;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _maxMembersController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    if (!_temporary && _selected.isEmpty) {
      setState(() => _error = '请至少选择 1 位联系人');
      return;
    }

    setState(() {
      _creating = true;
      _error = null;
    });

    ConversationSummary? createdConversation;
    try {
      final repository = ref.read(conversationRepositoryProvider);
      if (_temporary) {
        final result = await repository.createTemporaryRoom(
          title: _titleController.text.trim(),
          maxMembers: int.tryParse(_maxMembersController.text.trim()),
        );
        if (!mounted) return;
        await _showTemporaryRoomCode(context, result);
        if (mounted) {
          Navigator.of(context).pop(result.conversation);
        }
        return;
      }

      final selectedContacts = widget.contacts
          .where((contact) => _selected.contains(contact.id))
          .toList(growable: false);
      final fallbackTitle =
          selectedContacts.map((contact) => contact.title).join('、');
      final rawTitle = _titleController.text.trim().isEmpty
          ? fallbackTitle
          : _titleController.text.trim();
      final conversation = await repository.createGroupConversation(
        title: rawTitle.length > 120 ? rawTitle.substring(0, 120) : rawTitle,
        memberUserIds: selectedContacts.map((contact) => contact.id).toList(),
      );
      createdConversation = conversation;

      final members = await repository.listMemberKeys(
        conversation.id,
        verifySignatures: false,
      );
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
      final missingMembers = members
          .where((member) =>
              member.removedAt == null &&
              member.devices.where((device) => device.isActive).isEmpty)
          .map((member) =>
              member.displayName.isEmpty ? member.userId : member.displayName)
          .toList(growable: false);
      if (missingMembers.isNotEmpty) {
        throw AppError(
          '以下成员缺少可用设备密钥，暂时无法建群：${missingMembers.join('、')}',
        );
      }
      final nextKeyVersion = (conversation.currentKeyVersion ?? 0) + 1;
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
      if (error.code == 'INVALID_KEY_ENVELOPES' &&
          createdConversation != null) {
        try {
          await ref
              .read(conversationRepositoryProvider)
              .dissolveConversation(createdConversation.id);
        } catch (_) {}
      }
    } on StateError catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
      if (createdConversation != null) {
        try {
          await ref
              .read(conversationRepositoryProvider)
              .dissolveConversation(createdConversation.id);
        } catch (_) {}
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  Future<void> _showTemporaryRoomCode(
    BuildContext context,
    TemporaryRoomResult result,
  ) {
    final roomCode = result.roomCode;
    if (roomCode == null || roomCode.isEmpty) return Future.value();

    final payload = jsonEncode({
      'kind': 'e2ee-temporary-room-v1',
      'roomCode': roomCode,
    });
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('临时群组加入码'),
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
            SelectableText(
              roomCode,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text('关闭时间：${result.closesAt.toLocal()}'),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('进入群组'),
          ),
        ],
      ),
    );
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
            Text(
              _temporary ? '创建临时群组' : '创建群聊',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.groups_outlined),
                  label: Text('群聊'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.timer_outlined),
                  label: Text('临时群组'),
                ),
              ],
              selected: {_temporary},
              onSelectionChanged: _creating
                  ? null
                  : (value) => setState(() => _temporary = value.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: '名称',
                prefixIcon: Icon(Icons.groups_outlined),
              ),
            ),
            if (_temporary) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _maxMembersController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '人数上限',
                  prefixIcon: Icon(Icons.people_outline),
                ),
              ),
            ],
            if (!_temporary) ...[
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
                      subtitle: Text(ContactsPage._contactSubtitle(contact)),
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
            ],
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
              label: Text(
                _temporary ? '创建临时群组' : '创建群聊（${_selected.length + 1} 人）',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddContactSheet extends ConsumerStatefulWidget {
  const _AddContactSheet({this.initialScan = false});

  final bool initialScan;

  @override
  ConsumerState<_AddContactSheet> createState() => _AddContactSheetState();
}

class _AddContactSheetState extends ConsumerState<_AddContactSheet> {
  final _controller = TextEditingController();
  bool _searching = false;
  bool _didAutoScan = false;
  String? _error;
  UserSearchResult? _result;
  String? _resolvedKind;
  String? _resolvedValue;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialScan && !_didAutoScan && mounted) {
        _didAutoScan = true;
        _scan();
      }
    });
  }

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

  String? _parseRoomCode(String raw) {
    final trimmed = raw.trim();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic> &&
          decoded['kind'] == 'e2ee-temporary-room-v1') {
        return decoded['roomCode']?.toString().trim();
      }
    } catch (_) {}
    return trimmed.length >= 6 ? trimmed : null;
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
                kind: kind ?? 'contactCode',
                value: raw,
              );
      if (mounted) {
        setState(() {
          _controller.text = raw;
          _result = resolved;
          _resolvedKind = kind ?? 'contactCode';
          _resolvedValue = raw;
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
                            '扫描二维码',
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
        final roomCode = _parseRoomCode(raw);
        if (roomCode != null) {
          await _joinRoom(roomCode);
          return;
        }
        setState(() => _error = '二维码不是有效的联系人或临时群组邀请');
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
        final roomCode = raw == null ? null : _parseRoomCode(raw);
        if (roomCode != null) {
          await _joinRoom(roomCode);
          return;
        }
        setState(() => _error = '未识别到有效的联系人或临时群组二维码');
        return;
      }
      await _resolve(kind: parsed.kind, value: parsed.value);
    } finally {
      await scanController.dispose();
    }
  }

  Future<void> _joinRoom([String? value]) async {
    final controller = TextEditingController(text: value ?? '');
    final code = value ??
        await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('加入临时群组'),
            content: TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: '加入码'),
              textCapitalization: TextCapitalization.characters,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(controller.text.trim()),
                child: const Text('加入'),
              ),
            ],
          ),
        );
    controller.dispose();
    if (code == null || code.trim().isEmpty) return;

    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(conversationRepositoryProvider)
          .joinTemporaryRoom(code);
      if (mounted) {
        Navigator.of(context).pop();
        context.push('/chats/${result.conversation.id}');
      }
    } on AppError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _searching = false);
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
                labelText: '联络码或邮箱',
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
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _searching ? null : () => _joinRoom(),
              icon: const Icon(Icons.meeting_room_outlined),
              label: const Text('加入临时群组'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 10),
              Card(
                elevation: 0,
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(_result!.displayName),
                  subtitle: Text(
                    _result!.contactCode == null
                        ? _result!.email
                        : '${_result!.email}\n联络码：${_result!.contactCode}',
                  ),
                  isThreeLine: _result!.contactCode != null,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _searching
                    ? null
                    : () {
                        Navigator.of(context).pop((
                          user: _result!,
                          kind: _resolvedKind ?? 'email',
                          value: _resolvedValue ?? '',
                        ));
                      },
                child: const Text('添加此联系人'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
