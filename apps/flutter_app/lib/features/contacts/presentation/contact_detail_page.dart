import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../conversations/data/conversation_repository.dart';
import '../data/contact_repository.dart';

class ContactDetailPage extends ConsumerWidget {
  const ContactDetailPage({required this.contactId, super.key});

  final String contactId;

  Future<ContactEntry?> _load(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return null;
    return ref.read(contactRepositoryProvider).findById(userId, contactId);
  }

  Future<void> _editRemark(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final controller = TextEditingController(text: contact.remark ?? '');
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('编辑备注'),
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
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null) return;
    await ref.read(contactRepositoryProvider).updateRemark(
          userId,
          contact.id,
          next,
        );
    if (contact.conversationId != null) {
      await ref.read(conversationLocalSettingsProvider).writeRemark(
            userId,
            contact.conversationId!,
            next,
          );
    }
    ref.invalidate(contactsProvider);
  }

  Future<void> _sendMessage(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    if (contact.conversationId != null) {
      context.push('/chats/${contact.conversationId}');
      return;
    }
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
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
    await ref
        .read(contactRepositoryProvider)
        .attachConversation(userId, contact.id, conversation.id);
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      context.push('/chats/${conversation.id}');
    }
  }

  Future<void> _showContactQr(
    BuildContext context,
    ContactEntry contact,
  ) {
    final kind = contact.qrContactKind;
    final value = contact.qrContactValue;
    if (kind == null || value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前联系人暂无可分享的联络码或邮箱')),
      );
      return Future.value();
    }
    final payload = {
      'kind': 'e2ee-contact-v1',
      'type': kind,
      'value': value,
    };
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${contact.title} 的联络二维码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: jsonEncode(payload),
              version: QrVersions.auto,
              size: 240,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 12),
            SelectableText(
              kind == 'contactCode' ? '联络码：$value' : value,
            ),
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

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref.read(contactRepositoryProvider).remove(userId, contact.id);
    ref.invalidate(contactsProvider);
    if (context.mounted) context.pop();
  }

  Future<void> _toggleBlock(
    BuildContext context,
    WidgetRef ref,
    ContactEntry contact,
    bool blocked,
  ) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    await ref.read(contactRepositoryProvider).setBlocked(userId, contact.id, blocked);
    ref.invalidate(contactsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(blocked ? '已拉黑 ${contact.title}' : '已取消拉黑 ${contact.title}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<ContactEntry?>(
      future: _load(context, ref),
      builder: (context, snapshot) {
        final contact = snapshot.data;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Scaffold(
          backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
          appBar: AppBar(title: Text(contact?.title ?? '联系人详情')),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : contact == null
                  ? const Center(child: Text('联系人不存在'))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Card(
                          elevation: 0,
                          color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide.none,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                CircleAvatar(
                                  radius: 32,
                                  child: Text(
                                    contact.title.isEmpty
                                        ? '?'
                                        : contact.title.substring(0, 1),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  contact.title,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                if (contact.effectiveEmail != null) ...[
                                  const SizedBox(height: 4),
                                  Text(contact.effectiveEmail!),
                                ],
                                if (contact.effectiveContactCode != null) ...[
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    '联络码：${contact.effectiveContactCode}',
                                  ),
                                ],
                                if (contact.effectiveEmail == null &&
                                    contact.effectiveContactCode == null) ...[
                                  const SizedBox(height: 4),
                                  const Text('已从聊天保存，暂无联络码'),
                                ],
                                if (contact.preferredContactValue != null &&
                                    contact.preferredContactValue!.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '添加方式：${contact.preferredContactKind == 'email' ? '邮箱' : '联络码'} (${contact.preferredContactValue})',
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 0,
                          color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide.none,
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: const Icon(Icons.chat_outlined),
                                title: const Text('发送信息'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () =>
                                    _sendMessage(context, ref, contact),
                              ),
                              ListTile(
                                leading: const Icon(Icons.qr_code_2_outlined),
                                title: const Text('联络二维码'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _showContactQr(context, contact),
                              ),
                              ListTile(
                                leading: const Icon(Icons.edit_note_outlined),
                                title: const Text('编辑本地备注'),
                                subtitle: Text(contact.remark ?? '未设置'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _editRemark(context, ref, contact),
                              ),
                              ListTile(
                                leading: const Icon(Icons.delete_outline),
                                title: const Text('删除联系人'),
                                onTap: () => _delete(context, ref, contact),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          elevation: 0,
                          color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide.none,
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                leading: Icon(contact.blocked
                                    ? Icons.check_circle_outline
                                    : Icons.block_outlined),
                                title: Text(contact.blocked ? '取消黑名单' : '加入黑名单'),
                                subtitle: Text(contact.blocked
                                    ? '该联系人已从本机黑名单移除后可正常聊天'
                                    : '加入后将阻止此联系人给你发消息'),
                                onTap: () => _toggleBlock(
                                  context,
                                  ref,
                                  contact,
                                  !contact.blocked,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }
}
