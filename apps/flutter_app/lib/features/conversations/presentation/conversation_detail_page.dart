import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/network/service_connectivity.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/message_crypto.dart';
import '../../contacts/data/contact_repository.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/conversation_local_settings.dart';
import '../data/conversation_dtos.dart';
import '../data/conversation_repository.dart';
import 'widgets/message_bubble.dart';

final messagesProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref.watch(conversationRepositoryProvider).listMessages(conversationId);
});

final memberKeysProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .listMemberKeys(conversationId);
});

final conversationDetailProvider =
    FutureProvider.autoDispose.family((ref, String conversationId) {
  return ref
      .watch(conversationRepositoryProvider)
      .getConversation(conversationId);
});

final messageCryptoServiceProvider = Provider<MessageCryptoService>((ref) {
  return MessageCryptoService(
    identityKeyManager: ref.watch(identityKeyManagerProvider),
    groupKeyStore: ref.watch(groupKeyStoreProvider),
  );
});

bool canSendEncryptedMessage({
  required String? currentUserId,
  required IdentityKeyRecord? localRecord,
  required DevicePublicKeys? recipientDevice,
  required String? recipientUserId,
  required bool sending,
}) {
  final senderDeviceId = localRecord?.serverDeviceId;
  return currentUserId != null &&
      localRecord != null &&
      senderDeviceId != null &&
      senderDeviceId.isNotEmpty &&
      recipientDevice != null &&
      recipientDevice.keyId.isNotEmpty &&
      recipientUserId != null &&
      !sending;
}

class ConversationDetailPage extends ConsumerStatefulWidget {
  const ConversationDetailPage({required this.conversationId, super.key});

  final String conversationId;

  @override
  ConsumerState<ConversationDetailPage> createState() =>
      _ConversationDetailPageState();
}

class _ConversationDetailPageState
    extends ConsumerState<ConversationDetailPage> {
  final _messageController = TextEditingController();
  Timer? _detailRefreshTimer;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _detailRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final lifecycleState = WidgetsBinding.instance.lifecycleState;
      if (lifecycleState != null &&
          lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      unawaited(ref.read(messageSyncControllerProvider.notifier).syncNow());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(messageSyncControllerProvider.notifier).syncNow());
      }
    });
  }

  @override
  void dispose() {
    _detailRefreshTimer?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendEncrypted({
    required String senderUserId,
    required DevicePublicKeys recipientDevice,
    required String recipientUserId,
    required String senderDeviceId,
  }) async {
    setState(() => _sending = true);
    try {
      final encryptedMessage =
          await ref.read(messageCryptoServiceProvider).encryptMessage(
                plaintext: _messageController.text,
                senderUserId: senderUserId,
                recipientUserId: recipientUserId,
                recipientDevice: recipientDevice,
              );
      await ref.read(conversationRepositoryProvider).sendEncryptedMessage(
            conversationId: widget.conversationId,
            senderDeviceId: senderDeviceId,
            encryptedMessage: encryptedMessage,
          );
      _messageController.clear();
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  Future<void> _sendGroupEncrypted({
    required ConversationSummary conversation,
    required String senderUserId,
    required String senderDeviceId,
  }) async {
    final keyVersion = conversation.currentKeyVersion;
    if (keyVersion == null || keyVersion <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('缇ゅ瘑閽ョ増鏈笉鍙敤')),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      final repository = ref.read(conversationRepositoryProvider);
      final crypto = ref.read(messageCryptoServiceProvider);
      final envelopes = await repository.listGroupKeyEnvelopes(
        conversationId: conversation.id,
        recipientDeviceId: senderDeviceId,
      );
      await crypto.importGroupKeyEnvelopes(envelopes: envelopes);
      final encryptedMessage = await crypto.encryptGroupMessage(
        plaintext: _messageController.text,
        conversationId: conversation.id,
        senderUserId: senderUserId,
        senderDeviceId: senderDeviceId,
        keyVersion: keyVersion,
      );
      await repository.sendEncryptedMessage(
        conversationId: conversation.id,
        senderDeviceId: senderDeviceId,
        encryptedMessage: encryptedMessage,
        keyVersion: keyVersion,
      );
      _messageController.clear();
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  DevicePublicKeys? _recipientDevice(
    List<ConversationMemberKeys> members,
    String currentUserId,
  ) {
    for (final member in members) {
      if (member.userId != currentUserId && member.devices.isNotEmpty) {
        return member.devices.first;
      }
    }
    return null;
  }

  String? _recipientUserId(
    List<ConversationMemberKeys> members,
    String currentUserId,
  ) {
    for (final member in members) {
      if (member.userId != currentUserId && member.devices.isNotEmpty) {
        return member.userId;
      }
    }
    return null;
  }

  Future<void> _editRemark({
    required String userId,
    required String currentRemark,
    String? peerUserId,
  }) async {
    final controller = TextEditingController(text: currentRemark);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('聊天备注'),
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
    await ref
        .read(conversationLocalSettingsProvider)
        .writeRemark(userId, widget.conversationId, next);
    if (peerUserId != null) {
      final contact = await ref
          .read(contactRepositoryProvider)
          .findById(userId, peerUserId);
      if (contact != null) {
        await ref
            .read(contactRepositoryProvider)
            .updateRemark(userId, peerUserId, next);
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备注已保存在本机')),
      );
    }
  }

  Future<void> _refreshGroupKeys({
    required ConversationSummary conversation,
    required String senderDeviceId,
  }) async {
    try {
      final repository = ref.read(conversationRepositoryProvider);
      final crypto = ref.read(messageCryptoServiceProvider);
      final envelopes = await repository.listGroupKeyEnvelopes(
        conversationId: conversation.id,
        recipientDeviceId: senderDeviceId,
      );
      await crypto.importGroupKeyEnvelopes(envelopes: envelopes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('Imported ${envelopes.length} group key envelope(s).')),
      );
      ref.invalidate(messagesProvider(widget.conversationId));
    } on AppError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _showConversationSettings(
    ConversationSummary? conversation,
    List<ConversationMemberKeys> members,
    String? currentUserId,
    String? senderDeviceId,
  ) async {
    if (currentUserId == null) return;
    final settings = ref.read(conversationLocalSettingsProvider);
    final remark =
        await settings.readRemark(currentUserId, widget.conversationId) ?? '';
    if (!mounted) return;
    ConversationMemberKeys? peer;
    for (final member in members) {
      if (member.userId != currentUserId) {
        peer = member;
        break;
      }
    }
    final isGroup = conversation?.kind == 'group';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('聊天设置', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (isGroup && conversation != null) ...[
                Card(
                  elevation: 0,
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.groups_outlined),
                    ),
                    title: Text(conversation.title ?? 'Group chat'),
                    subtitle: Text(
                      '${members.length} members · key v${conversation.currentKeyVersion ?? '-'}',
                    ),
                    trailing: senderDeviceId == null
                        ? null
                        : IconButton.filledTonal(
                            tooltip: 'Refresh group keys',
                            onPressed: () {
                              Navigator.of(context).pop();
                              unawaited(_refreshGroupKeys(
                                conversation: conversation,
                                senderDeviceId: senderDeviceId,
                              ));
                            },
                            icon: const Icon(Icons.key_outlined),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Messages use the current group key version. Old messages stay tied to the key version they were sent with.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
              ],
              ListTile(
                leading: const Icon(Icons.edit_note_outlined),
                title: const Text('备注'),
                subtitle: Text(remark.isEmpty ? '未设置' : remark),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).pop();
                  _editRemark(
                    userId: currentUserId,
                    currentRemark: remark,
                    peerUserId: peer?.userId,
                  );
                },
              ),
              if (!isGroup && peer != null)
                Builder(builder: (context) {
                  final peerMember = peer!;
                  return ListTile(
                    leading: const Icon(Icons.person_add_alt_1_outlined),
                    title: const Text('添加到联系人'),
                    subtitle: Text(peerMember.displayName),
                    onTap: () async {
                      await ref.read(contactRepositoryProvider).addEntry(
                            currentUserId,
                            ContactEntry(
                              id: peerMember.userId,
                              email: peerMember.userId,
                              displayName: peerMember.displayName,
                              remark: remark.isEmpty ? null : remark,
                              conversationId: widget.conversationId,
                            ),
                          );
                      if (context.mounted) Navigator.of(context).pop();
                      if (mounted) {
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text('已添加 ${peerMember.displayName}'),
                          ),
                        );
                      }
                    },
                  );
                }),
              const Divider(),
              Text(
                isGroup ? 'Group members' : '成员设备',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final member in members)
                Card(
                  elevation: 0,
                  child: ExpansionTile(
                    leading: Icon(
                      member.userId == currentUserId
                          ? Icons.person_outline
                          : Icons.person_pin_outlined,
                    ),
                    title: Text(member.displayName),
                    subtitle: Text(
                      member.userId == currentUserId ? '我' : member.userId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    children: [
                      if (member.devices.isEmpty)
                        const ListTile(title: Text('暂无设备密钥')),
                      for (final device in member.devices)
                        ListTile(
                          title: SelectableText('设备 ID：${device.deviceId}'),
                          subtitle: SelectableText(
                            '指纹：${device.publicFingerprint}',
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(messageSyncControllerProvider, (previous, next) {
      if (previous?.lastSyncedAt != next.lastSyncedAt) {
        ref.invalidate(messagesProvider(widget.conversationId));
      }
    });

    final session = ref.watch(sessionControllerProvider);
    final currentUser = session.user;
    final messages = ref.watch(messagesProvider(widget.conversationId));
    final conversation =
        ref.watch(conversationDetailProvider(widget.conversationId));
    final memberKeys = ref.watch(memberKeysProvider(widget.conversationId));
    final localKey = ref.watch(identityKeyRecordProvider);
    final connectivity = ref.watch(serviceConnectivityProvider);

    final localRecord = localKey.valueOrNull;
    final members = memberKeys.valueOrNull ?? const <ConversationMemberKeys>[];
    final recipientDevice =
        currentUser == null ? null : _recipientDevice(members, currentUser.id);
    final recipientUserId =
        currentUser == null ? null : _recipientUserId(members, currentUser.id);
    final senderDeviceId = localRecord?.serverDeviceId;
    final hasLocalDeviceKeys = localRecord != null &&
        senderDeviceId != null &&
        senderDeviceId.isNotEmpty;
    final conversationValue = conversation.valueOrNull;
    final isGroup = conversationValue?.kind == 'group';
    final canSend = canSendEncryptedMessage(
      currentUserId: currentUser?.id,
      localRecord: localRecord,
      recipientDevice: isGroup
          ? const DevicePublicKeys(
              keyId: 'group',
              deviceId: 'group',
              identityPublicKey: 'group',
              identityAlgorithm: 'Group',
              encryptionPublicKey: 'group',
              encryptionAlgorithm: 'Group',
              publicFingerprint: 'GROUP',
            )
          : recipientDevice,
      recipientUserId: isGroup ? widget.conversationId : recipientUserId,
      sending: _sending,
    );
    final titleFuture = currentUser == null
        ? Future<String?>.value(null)
        : ref
            .read(conversationLocalSettingsProvider)
            .readRemark(currentUser.id, widget.conversationId);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/chats');
            }
          },
        ),
        title: FutureBuilder<String?>(
          future: titleFuture,
          builder: (context, snapshot) {
            final remark = snapshot.data?.trim();
            String? peerName;
            for (final member in members) {
              if (member.userId != currentUser?.id) {
                peerName = member.displayName;
                break;
              }
            }
            final fallbackTitle = isGroup
                ? (conversationValue?.title ?? 'Group chat')
                : (peerName ?? '会话');
            final title =
                remark == null || remark.isEmpty ? fallbackTitle : remark;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (!connectivity.reachable)
                  Text(
                    connectivity.message ?? '无法连接至服务端',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                  ),
                if (connectivity.reachable && isGroup)
                  Text(
                    '${members.length} members · key v${conversationValue?.currentKeyVersion ?? '-'}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            );
          },
        ),
        actions: [
          IconButton(
            tooltip: '聊天设置',
            onPressed: () => _showConversationSettings(
              conversationValue,
              members,
              currentUser?.id,
              senderDeviceId,
            ),
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!hasLocalDeviceKeys) const _StatusBanner(text: '请先在密钥管理页生成设备密钥'),
          if (hasLocalDeviceKeys &&
              memberKeys.hasValue &&
              recipientDevice == null &&
              !isGroup)
            const _StatusBanner(text: '对方尚未上传设备密钥，无法加密消息'),
          if (hasLocalDeviceKeys &&
              isGroup &&
              conversationValue?.currentKeyVersion != null)
            _GroupKeyStatusBanner(
              conversationId: widget.conversationId,
              keyVersion: conversationValue!.currentKeyVersion!,
            ),
          Expanded(
            child: messages.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text(error.toString())),
              data: (items) {
                if (items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(messagesProvider(widget.conversationId));
                      await ref
                          .read(messageSyncControllerProvider.notifier)
                          .syncNow();
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 220),
                        Center(child: Text('暂无密文消息')),
                      ],
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(messagesProvider(widget.conversationId));
                    await ref
                        .read(messageSyncControllerProvider.notifier)
                        .syncNow();
                  },
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _DecryptingMessageBubble(
                        message: items[index],
                        currentUserId: currentUser?.id,
                        conversationId: widget.conversationId,
                        senderDeviceId: senderDeviceId,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: '输入后在本地加密再发送',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(22)),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: canSend
                        ? () {
                            if (isGroup && conversationValue != null) {
                              unawaited(_sendGroupEncrypted(
                                conversation: conversationValue,
                                senderUserId: currentUser!.id,
                                senderDeviceId: senderDeviceId!,
                              ));
                              return;
                            }
                            unawaited(_sendEncrypted(
                              senderUserId: currentUser!.id,
                              recipientUserId: recipientUserId!,
                              recipientDevice: recipientDevice!,
                              senderDeviceId: senderDeviceId!,
                            ));
                          }
                        : null,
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

class _DecryptingMessageBubble extends ConsumerWidget {
  const _DecryptingMessageBubble({
    required this.message,
    required this.currentUserId,
    required this.conversationId,
    required this.senderDeviceId,
  });

  final CiphertextMessage message;
  final String? currentUserId;
  final String conversationId;
  final String? senderDeviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = currentUserId;
    if (userId == null) {
      return MessageBubble(
        message: message,
        text: '消息无法解密',
        isMine: false,
        failed: true,
      );
    }

    return FutureBuilder<DecryptedMessage>(
      future: _decrypt(ref, userId),
      builder: (context, snapshot) {
        final decrypted = snapshot.data;
        if (decrypted == null) {
          return MessageBubble(
            message: message,
            text: '正在解密...',
            isMine: message.senderUserId == userId,
          );
        }
        return MessageBubble(
          message: message,
          text: decrypted.text,
          isMine: message.senderUserId == userId,
          failed: decrypted.failed,
          placeholder: decrypted.isPlaceholder,
        );
      },
    );
  }

  Future<DecryptedMessage> _decrypt(WidgetRef ref, String userId) async {
    final crypto = ref.read(messageCryptoServiceProvider);
    final deviceId = senderDeviceId;
    if (deviceId != null && deviceId.isNotEmpty) {
      final envelopes =
          await ref.read(conversationRepositoryProvider).listGroupKeyEnvelopes(
                conversationId: conversationId,
                recipientDeviceId: deviceId,
              );
      await crypto.importGroupKeyEnvelopes(envelopes: envelopes);
    }
    return crypto.decryptMessage(
      message: message,
      currentUserId: userId,
    );
  }
}

class _GroupKeyStatusBanner extends ConsumerWidget {
  const _GroupKeyStatusBanner({
    required this.conversationId,
    required this.keyVersion,
  });

  final String conversationId;
  final int keyVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<bool>(
      future: ref.read(messageCryptoServiceProvider).hasGroupKey(
            conversationId: conversationId,
            keyVersion: keyVersion,
          ),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data == true) {
          return const SizedBox.shrink();
        }
        return _StatusBanner(
          text:
              'Group key v$keyVersion is not in local secure storage. Open chat settings and refresh group keys.',
        );
      },
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.info_outline),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}
