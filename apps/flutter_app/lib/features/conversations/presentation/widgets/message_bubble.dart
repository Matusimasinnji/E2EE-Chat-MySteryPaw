import 'package:flutter/material.dart';

import '../../data/conversation_dtos.dart';
import 'swipe_reply_container.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.text,
    required this.isMine,
    this.failed = false,
    this.placeholder = false,
    this.quotePreview,
    this.recalled = false,
    this.loading = false,
    this.senderName,
    this.onReply,
    this.onRecall,
    this.highlighted = false,
    super.key,
  });

  final CiphertextMessage message;
  final String text;
  final bool isMine;
  final bool failed;
  final bool placeholder;
  final String? quotePreview;
  final bool recalled;
  final bool loading;
  final String? senderName;
  final VoidCallback? onReply;
  final VoidCallback? onRecall;
  final bool highlighted;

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
              if (!recalled) ...[
                const SizedBox(height: 12),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  children: [
                    if (onReply != null)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onReply?.call();
                        },
                        icon: const Icon(Icons.reply),
                        label: const Text('引用'),
                      ),
                    if (onRecall != null)
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          onRecall?.call();
                        },
                        icon: const Icon(Icons.undo),
                        label: const Text('撤回'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bubbleColor = loading
        ? colorScheme.surfaceContainerHighest
        : recalled
            ? colorScheme.surfaceContainerHighest
            : failed
                ? colorScheme.errorContainer
                : placeholder
                    ? colorScheme.surfaceContainerHighest
                    : isMine
                        ? colorScheme.primaryContainer
                        : colorScheme.surfaceContainerHighest;
    final textColor = loading
        ? colorScheme.onSurfaceVariant
        : recalled
            ? colorScheme.onSurfaceVariant
            : failed
                ? colorScheme.onErrorContainer
                : isMine
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant;

    return SwipeReplyContainer(
      enabled: !recalled && !loading,
      onReply: onReply,
      child: GestureDetector(
        onLongPress: () => _showDetails(context),
        child: Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: bubbleColor,
                border: highlighted
                    ? Border.all(
                        color: colorScheme.tertiary,
                        width: 2,
                      )
                    : null,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isMine ? 18 : 4),
                  bottomRight: Radius.circular(isMine ? 4 : 18),
                ),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Column(
                  crossAxisAlignment: isMine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (quotePreview != null && quotePreview!.isNotEmpty) ...[
                      Container(
                        constraints: const BoxConstraints(maxWidth: 280),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surface.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(8),
                          border: Border(
                            left: BorderSide(
                              width: 3,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                        child: Text(
                          quotePreview!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (senderName != null && !isMine)
                      Text(
                        senderName!,
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                      ),
                    if (loading)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else ...[
                      Text(
                        recalled ? '消息已撤回' : text,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: textColor,
                              fontStyle: recalled
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        message.createdAt.toLocal().toString().substring(11, 16),
                        style:
                            Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: textColor.withValues(alpha: 0.72),
                                ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
