import 'package:flutter/material.dart';

import '../../data/conversation_dtos.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.text,
    required this.isMine,
    this.failed = false,
    this.placeholder = false,
    super.key,
  });

  final CiphertextMessage message;
  final String text;
  final bool isMine;
  final bool failed;
  final bool placeholder;

  void _showDetails(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('消息信息', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              SelectableText('发送时间：${message.createdAt.toLocal()}'),
              const SizedBox(height: 8),
              SelectableText('发送设备 ID：${message.senderDeviceId}'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bubbleColor = failed
        ? colorScheme.errorContainer
        : placeholder
            ? colorScheme.surfaceContainerHighest
            : isMine
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest;
    final textColor = failed
        ? colorScheme.onErrorContainer
        : isMine
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurfaceVariant;

    return GestureDetector(
      onLongPress: () => _showDetails(context),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isMine ? 18 : 4),
                bottomRight: Radius.circular(isMine ? 4 : 18),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment:
                    isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    text,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: textColor,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message.createdAt.toLocal().toString().substring(11, 16),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: textColor.withValues(alpha: 0.72),
                        ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
