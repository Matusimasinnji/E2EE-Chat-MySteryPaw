import 'dart:typed_data';

import 'package:flutter/material.dart';

class VideoAttachmentView extends StatelessWidget {
  const VideoAttachmentView({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
    required this.isMine,
    required this.createdAt,
    super.key,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
  final bool isMine;
  final DateTime createdAt;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isMine
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(Icons.videocam_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('当前平台暂不支持内置视频播放'),
              const SizedBox(height: 8),
              Text(
                createdAt.toLocal().toString().substring(11, 16),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
