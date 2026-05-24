import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/platform/platform_info.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_dtos.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../conversations/presentation/widgets/swipe_reply_container.dart';
import '../data/attachment_crypto.dart';
import '../data/attachment_dtos.dart';
import '../data/attachment_repository.dart';
import 'video_attachment_view.dart';

class AttachmentMessageBubble extends ConsumerStatefulWidget {
  const AttachmentMessageBubble({
    required this.message,
    required this.payload,
    required this.isMine,
    this.onReply,
    this.onRecall,
    super.key,
  });

  final CiphertextMessage message;
  final AttachmentMessagePayload payload;
  final bool isMine;
  final VoidCallback? onReply;
  final VoidCallback? onRecall;

  @override
  ConsumerState<AttachmentMessageBubble> createState() =>
      _AttachmentMessageBubbleState();
}

class _AttachmentMessageBubbleState
    extends ConsumerState<AttachmentMessageBubble> {
  Future<Uint8List>? _bytesFuture;

  @override
  void initState() {
    super.initState();
    unawaited(_startAutoDownloadIfNeeded());
  }

  Future<void> _startAutoDownloadIfNeeded() async {
    if (await _shouldAutoDownload() && mounted) {
      setState(_startDownload);
    }
  }

  Future<bool> _shouldAutoDownload() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return false;
    if (widget.message.senderUserId == userId) return true;
    final threshold = await ref
        .read(conversationLocalSettingsProvider)
        .autoDownloadBytesForConversation(
          userId,
          widget.message.conversationId,
        );
    return threshold > 0 && widget.payload.originalSize <= threshold;
  }

  void _startDownload() {
    _bytesFuture ??= _loadBytes();
  }

  Future<Uint8List> _loadBytes() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId != null) {
      final cached = await ref
          .read(conversationCacheRepositoryProvider)
          .readAttachmentBytes(userId, widget.payload.attachmentId);
      if (cached != null) {
        return Uint8List.fromList(cached);
      }
    }

    final repository = ref.read(attachmentRepositoryProvider);
    final downloadUrl = await repository.getDownloadUrl(
      attachmentId: widget.payload.attachmentId,
    );
    final encryptedBytes = await repository.downloadEncryptedBytes(
      downloadUrl: downloadUrl,
    );
    final bytes = await decryptAttachment(
      EncryptedAttachmentPayload(
        ciphertext: encryptedBytes,
        fileKey: widget.payload.fileKey,
        fileNonce: widget.payload.fileNonce,
        ciphertextSha256: widget.payload.ciphertextSha256,
        originalSize: widget.payload.originalSize,
      ),
    );
    if (userId != null) {
      await ref
          .read(conversationCacheRepositoryProvider)
          .writeAttachmentBytes(userId, widget.payload.attachmentId, bytes);
    }
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final payload = widget.payload;
    final alignment =
        widget.isMine ? Alignment.centerRight : Alignment.centerLeft;
    return SwipeReplyContainer(
      onReply: widget.onReply,
      child: GestureDetector(
        onLongPress: () => _showActions(context),
        child: Align(
          alignment: alignment,
          child: _bytesFuture == null
              ? _DownloadPrompt(
                  payload: payload,
                  isMine: widget.isMine,
                  onDownload: () => setState(_startDownload),
                )
              : FutureBuilder<Uint8List>(
                  future: _bytesFuture,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _ErrorAttachment(
                        text: switch (payload.type) {
                          AttachmentKind.image => '图片加载失败',
                          AttachmentKind.video => '视频加载失败',
                          AttachmentKind.sticker => '表情加载失败',
                          AttachmentKind.file => '文件加载失败',
                        },
                      );
                    }
                    if (!snapshot.hasData) {
                      return _LoadingAttachment(
                        isSticker: payload.type == AttachmentKind.sticker,
                      );
                    }
                    final bytes = snapshot.data!;
                    return switch (payload.type) {
                      AttachmentKind.image => _ImageAttachment(
                          bytes: bytes,
                          isMine: widget.isMine,
                          createdAt: widget.message.createdAt,
                        ),
                      AttachmentKind.video => VideoAttachmentView(
                          bytes: bytes,
                          fileName: payload.fileName?.trim().isNotEmpty == true
                              ? payload.fileName!.trim()
                              : 'video.mp4',
                          mimeType: payload.mimeType,
                          isMine: widget.isMine,
                          createdAt: widget.message.createdAt,
                        ),
                      AttachmentKind.sticker =>
                        _StickerAttachment(bytes: bytes),
                      AttachmentKind.file => _FileAttachment(
                          bytes: bytes,
                          payload: payload,
                          isMine: widget.isMine,
                          createdAt: widget.message.createdAt,
                        ),
                    };
                  },
                ),
        ),
      ),
    );
  }

  void _showActions(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: OverflowBar(
            alignment: MainAxisAlignment.end,
            children: [
              if (widget.onReply != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onReply?.call();
                  },
                  icon: const Icon(Icons.reply),
                  label: const Text('引用'),
                ),
              if (widget.onRecall != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onRecall?.call();
                  },
                  icon: const Icon(Icons.undo),
                  label: const Text('撤回'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DownloadPrompt extends StatelessWidget {
  const _DownloadPrompt({
    required this.payload,
    required this.isMine,
    required this.onDownload,
  });

  final AttachmentMessagePayload payload;
  final bool isMine;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final name = switch (payload.type) {
      AttachmentKind.image => '图片附件',
      AttachmentKind.video => payload.fileName?.trim().isNotEmpty == true
          ? payload.fileName!.trim()
          : '视频附件',
      AttachmentKind.sticker => '表情包',
      AttachmentKind.file => payload.fileName?.trim().isNotEmpty == true
          ? payload.fileName!.trim()
          : 'encrypted-file',
    };
    final icon = switch (payload.type) {
      AttachmentKind.image => Icons.image_outlined,
      AttachmentKind.video => Icons.videocam_outlined,
      AttachmentKind.sticker => Icons.emoji_emotions_outlined,
      AttachmentKind.file => Icons.insert_drive_file_outlined,
    };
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
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(_formatBytes(payload.originalSize)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: onDownload,
                icon: const Icon(Icons.download),
                label: const Text('下载并解密'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageAttachment extends StatelessWidget {
  const _ImageAttachment({
    required this.bytes,
    required this.isMine,
    required this.createdAt,
  });

  final Uint8List bytes;
  final bool isMine;
  final DateTime createdAt;

  Future<void> _saveToAlbum(BuildContext context) async {
    if (PlatformInfo.isWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('网页端暂不支持保存到相册')),
      );
      return;
    }
    try {
      await Gal.putImageBytes(
        bytes,
        album: '匿爪',
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('图片已保存到相册')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存图片失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isMine
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: GestureDetector(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (context) => Dialog(
                    child: InteractiveViewer(child: Image.memory(bytes)),
                  ),
                ),
                child: Image.memory(
                  bytes,
                  width: 240,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _saveToAlbum(context),
                  icon: const Icon(Icons.save_alt_outlined),
                  label: const Text('保存到相册'),
                ),
                Text(
                  createdAt.toLocal().toString().substring(11, 16),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StickerAttachment extends StatelessWidget {
  const _StickerAttachment({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    return Image.memory(
      bytes,
      width: 160,
      height: 160,
      fit: BoxFit.contain,
    );
  }
}

class _FileAttachment extends StatelessWidget {
  const _FileAttachment({
    required this.bytes,
    required this.payload,
    required this.isMine,
    required this.createdAt,
  });

  final Uint8List bytes;
  final AttachmentMessagePayload payload;
  final bool isMine;
  final DateTime createdAt;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final name = payload.fileName?.trim().isNotEmpty == true
        ? payload.fileName!.trim()
        : 'encrypted-file';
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
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.insert_drive_file_outlined),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(_formatBytes(payload.originalSize)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  final savedPath = await FilePicker.platform.saveFile(
                    dialogTitle: '保存文件',
                    fileName: name,
                    bytes: bytes,
                  );
                  if (savedPath != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('文件已保存')),
                    );
                  }
                },
                icon: const Icon(Icons.save_alt),
                label: const Text('保存到本地'),
              ),
              TextButton.icon(
                onPressed: () => SharePlus.instance.share(
                  ShareParams(
                    files: [
                      XFile.fromData(
                        bytes,
                        name: name,
                        mimeType: payload.mimeType,
                      ),
                    ],
                  ),
                ),
                icon: const Icon(Icons.open_in_new),
                label: const Text('打开 / 分享'),
              ),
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

class _LoadingAttachment extends StatelessWidget {
  const _LoadingAttachment({required this.isSticker});

  final bool isSticker;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: isSticker ? 160 : 220,
      height: isSticker ? 160 : 80,
      child: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _ErrorAttachment extends StatelessWidget {
  const _ErrorAttachment({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onErrorContainer,
          ),
        ),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
