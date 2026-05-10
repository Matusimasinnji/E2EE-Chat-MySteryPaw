import 'package:flutter/material.dart';

import '../../data/conversation_dtos.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.text,
    this.failed = false,
    this.placeholder = false,
    super.key,
  });

  final CiphertextMessage message;
  final String text;
  final bool failed;
  final bool placeholder;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Card(
          color: failed
              ? colorScheme.errorContainer
              : placeholder
                  ? colorScheme.surfaceContainerHighest
                  : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'from ${message.senderDeviceId}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
