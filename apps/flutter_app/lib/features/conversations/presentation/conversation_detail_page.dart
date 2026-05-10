import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/message_crypto.dart';
import '../../keys/data/device_key_repository.dart';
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

final messageCryptoServiceProvider = Provider<MessageCryptoService>((ref) {
  return MessageCryptoService(
    identityKeyManager: ref.watch(identityKeyManagerProvider),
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
    final memberKeys = ref.watch(memberKeysProvider(widget.conversationId));
    final localKey = ref.watch(identityKeyRecordProvider);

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
    final canSend = canSendEncryptedMessage(
      currentUserId: currentUser?.id,
      localRecord: localRecord,
      recipientDevice: recipientDevice,
      recipientUserId: recipientUserId,
      sending: _sending,
    );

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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('会话详情'),
            Text(
              widget.conversationId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (!hasLocalDeviceKeys) const _StatusBanner(text: '请先在密钥管理页生成设备密钥'),
          if (hasLocalDeviceKeys &&
              memberKeys.hasValue &&
              recipientDevice == null)
            const _StatusBanner(text: '对方尚未上传设备密钥，无法加密消息'),
          Expanded(
            child: messages.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text(error.toString())),
              data: (items) {
                if (items.isEmpty) {
                  return const Center(child: Text('暂无密文消息'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _DecryptingMessageBubble(
                      message: items[index],
                      currentUserId: currentUser?.id,
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      decoration: const InputDecoration(
                        hintText: '输入后在本地加密再发送',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: canSend
                        ? () => _sendEncrypted(
                              senderUserId: currentUser!.id,
                              recipientUserId: recipientUserId!,
                              recipientDevice: recipientDevice!,
                              senderDeviceId: senderDeviceId!,
                            )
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
  });

  final CiphertextMessage message;
  final String? currentUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = currentUserId;
    if (userId == null) {
      return MessageBubble(message: message, text: '消息无法解密', failed: true);
    }

    return FutureBuilder<DecryptedMessage>(
      future: ref.read(messageCryptoServiceProvider).decryptMessage(
            message: message,
            currentUserId: userId,
          ),
      builder: (context, snapshot) {
        final decrypted = snapshot.data;
        if (decrypted == null) {
          return MessageBubble(message: message, text: '正在解密...');
        }
        return MessageBubble(
          message: message,
          text: decrypted.text,
          failed: decrypted.failed,
          placeholder: decrypted.isPlaceholder,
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
