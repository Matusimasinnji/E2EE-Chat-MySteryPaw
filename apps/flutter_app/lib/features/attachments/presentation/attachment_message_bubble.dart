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
    this.senderName,
    this.onReply,
    this.onRecall,
    super.key,
  });

  final CiphertextMessage message;
  final AttachmentMessagePayload payload;
  final bool isMine;
  final String? senderName;
  final VoidCallback? onReply;
  final VoidCallback? onRecall;

  @override
  ConsumerState<AttachmentMessageBubble> createState() =>
      _AttachmentMessageBubbleState();
}

class _AttachmentMessageBubbleState
    extends ConsumerState<AttachmentMessageBubble> {
  Future<Uint8List>? _bytesFuture;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    unawaited(_startAutoDownloadIfNeeded());
  }

  Future<void> _startAutoDownloadIfNeeded() async {
    if (await _shouldAutoDownload() && mounted) {
      _startDownload();
    }
  }

  Future<bool> _shouldAutoDownload() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return false;
    return true;
  }

  Future<void> _startDownload() async {
    if (_bytesFuture != null) return;
    setState(() => _downloadProgress = 0);
    final future = _loadBytes(
      onReceiveProgress: (received, total) {
        if (!mounted) return;
        if (total <= 0) {
          setState(() => _downloadProgress = null);
          return;
        }
        setState(() => _downloadProgress = received / total);
      },
    );
    setState(() => _bytesFuture = future);
    try {
      await future;
    } finally {
      if (mounted) {
        setState(() => _downloadProgress = null);
      }
    }
  }

  Future<Uint8List> _ensureBytesLoaded() async {
    if (_bytesFuture == null) {
      await _startDownload();
    }
    return _bytesFuture!;
  }

  Future<Uint8List> _loadBytes({
    void Function(int received, int total)? onReceiveProgress,
  }) async {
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
      onReceiveProgress: onReceiveProgress,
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

  Future<void> _saveToDevice(Uint8List bytes, String fileName) async {
    if (widget.payload.type == AttachmentKind.image && !PlatformInfo.isWeb) {
      await Gal.putImageBytes(bytes, album: 'NikuChat');
      return;
    }
    await FilePicker.platform.saveFile(
      dialogTitle: '保存附件',
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<void> _shareBytes(Uint8List bytes, String fileName) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            name: fileName,
            mimeType: widget.payload.mimeType,
          ),
        ],
      ),
    );
  }

  String get _displayName {
    final trimmed = widget.payload.fileName?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
    return switch (widget.payload.type) {
      AttachmentKind.image => '图片',
      AttachmentKind.video => '视频',
      AttachmentKind.sticker => '表情包',
      AttachmentKind.file => '附件',
    };
  }

  String get _detailTimeText {
    final local = widget.message.createdAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  Future<void> _showImageActions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.save_alt_outlined),
              title: const Text('保存到本地'),
              onTap: () async {
                Navigator.of(context).pop();
                final messenger = ScaffoldMessenger.of(this.context);
                try {
                  final bytes = await _ensureBytesLoaded();
                  if (!mounted) return;
                  await _saveToDevice(bytes, _displayName);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('已保存到本地')),
                  );
                } catch (error) {
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(content: Text('保存失败：$error')),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new_outlined),
              title: const Text('打开 / 分享'),
              onTap: () async {
                Navigator.of(context).pop();
                final bytes = await _ensureBytesLoaded();
                if (!mounted) return;
                await _shareBytes(bytes, _displayName);
              },
            ),
            if (widget.onReply != null)
              ListTile(
                leading: const Icon(Icons.reply_outlined),
                title: const Text('引用'),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onReply?.call();
                },
              ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('详情'),
              onTap: () {
                Navigator.of(context).pop();
                _showDetailsSheet();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showFileActions() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.open_in_new_outlined),
              title: const Text('打开 / 分享'),
              onTap: () async {
                Navigator.of(context).pop();
                final bytes = await _ensureBytesLoaded();
                if (!mounted) return;
                await _shareBytes(bytes, _displayName);
              },
            ),
            ListTile(
              leading: const Icon(Icons.save_alt_outlined),
              title: const Text('保存到本地'),
              onTap: () async {
                Navigator.of(context).pop();
                final messenger = ScaffoldMessenger.of(this.context);
                try {
                  final bytes = await _ensureBytesLoaded();
                  if (!mounted) return;
                  await _saveToDevice(bytes, _displayName);
                  messenger.showSnackBar(
                    const SnackBar(content: Text('已保存到本地')),
                  );
                } catch (error) {
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(content: Text('保存失败：$error')),
                  );
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('查看详情'),
              onTap: () {
                Navigator.of(context).pop();
                _showDetailsSheet();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetailsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _displayName,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 16),
              _DetailRow(
                  label: '类型', value: _attachmentTypeText(widget.payload.type)),
              _DetailRow(
                  label: '大小',
                  value: _formatBytes(widget.payload.originalSize)),
              _DetailRow(label: '加密', value: '已加密'),
              _DetailRow(label: 'MIME', value: widget.payload.mimeType),
              _DetailRow(label: '发送时间', value: _detailTimeText),
              _DetailRow(label: '设备 ID', value: widget.message.senderDeviceId),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openImageViewer(Uint8List bytes) async {
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: _ImageViewerPage(
                bytes: bytes, tag: widget.payload.attachmentId),
          );
        },
      ),
    );
  }

  Widget _buildBody(AsyncSnapshot<Uint8List> snapshot) {
    if (snapshot.hasError) {
      return _ErrorAttachment(
        text: switch (widget.payload.type) {
          AttachmentKind.image => '图片加载失败',
          AttachmentKind.video => '视频加载失败',
          AttachmentKind.sticker => '表情包加载失败',
          AttachmentKind.file => '附件加载失败',
        },
      );
    }
    if (!snapshot.hasData) {
      if (widget.payload.type == AttachmentKind.sticker) {
        return const _StickerPlaceholder();
      }
      if (widget.payload.type == AttachmentKind.file) {
        return _FileCard(
          name: _displayName,
          meta: '${_formatBytes(widget.payload.originalSize)} · 已加密',
          onTap: _showFileActions,
        );
      }
      return _AttachmentDownloadCard(
        payload: widget.payload,
        size: _visualSizeForPayload(widget.payload),
        progress: _downloadProgress,
        onTap: _startDownload,
      );
    }

    final bytes = snapshot.data!;
    return switch (widget.payload.type) {
      AttachmentKind.image => _ImageThumbnail(
          bytes: bytes,
          size: _visualSizeForPayload(widget.payload),
          tag: widget.payload.attachmentId,
          onTap: () => _openImageViewer(bytes),
        ),
      AttachmentKind.video => VideoAttachmentView(
          bytes: bytes,
          fileName: _displayName,
          mimeType: widget.payload.mimeType,
          isMine: widget.isMine,
          createdAt: widget.message.createdAt,
        ),
      AttachmentKind.sticker => _StickerAttachment(bytes: bytes),
      AttachmentKind.file => _FileCard(
          name: _displayName,
          meta: '${_formatBytes(widget.payload.originalSize)} · 已加密',
          onTap: _showFileActions,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final alignment =
        widget.isMine ? Alignment.centerRight : Alignment.centerLeft;
    final isSticker = widget.payload.type == AttachmentKind.sticker;
    final pendingBody = isSticker
        ? const SizedBox.shrink()
        : _buildBody(const AsyncSnapshot<Uint8List>.nothing());
    final VoidCallback? longPressHandler = switch (widget.payload.type) {
      AttachmentKind.image => () => unawaited(_showImageActions()),
      AttachmentKind.file => () => unawaited(_showFileActions()),
      AttachmentKind.sticker => widget.onReply,
      AttachmentKind.video => widget.onReply,
    };

    final content = _bytesFuture == null
        ? pendingBody
        : FutureBuilder<Uint8List>(
            future: _bytesFuture,
            builder: (context, snapshot) => _buildBody(snapshot),
          );
    final bubble = widget.senderName == null || widget.isMine
        ? content
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 4),
                child: Text(
                  widget.senderName!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              content,
            ],
          );

    return SwipeReplyContainer(
      onReply: widget.onReply,
      child: GestureDetector(
        onLongPress: longPressHandler,
        child: Align(
          alignment: alignment,
          child: bubble,
        ),
      ),
    );
  }
}

Size _visualSizeForPayload(AttachmentMessagePayload payload) {
  if (payload.type == AttachmentKind.sticker) {
    return const Size.square(160);
  }
  if (payload.type == AttachmentKind.video) {
    return const Size(280, 158);
  }
  if (payload.type != AttachmentKind.image) {
    return const Size(280, 88);
  }
  final width = payload.width ?? 0;
  final height = payload.height ?? 0;
  if (width <= 0 || height <= 0) {
    return const Size(240, 180);
  }
  final ratio = width / height;
  final targetWidth = ratio >= 1 ? 240.0 : (240.0 * ratio).clamp(120.0, 240.0);
  final targetHeight = ratio >= 1 ? (240.0 / ratio).clamp(120.0, 240.0) : 240.0;
  return Size(targetWidth, targetHeight);
}

class _AttachmentDownloadCard extends StatelessWidget {
  const _AttachmentDownloadCard({
    required this.payload,
    required this.size,
    required this.progress,
    required this.onTap,
  });

  final AttachmentMessagePayload payload;
  final Size size;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final downloading = progress != null;
    final hasPreview = payload.type == AttachmentKind.image ||
        payload.type == AttachmentKind.video;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: hasPreview ? size.width : 280,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasPreview)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      height: size.height,
                      width: size.width,
                      color: scheme.surfaceContainer,
                      alignment: Alignment.center,
                      child: Icon(
                        payload.type == AttachmentKind.video
                            ? Icons.videocam_outlined
                            : Icons.image_outlined,
                        size: 42,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Row(
                    children: [
                      Icon(
                        payload.type == AttachmentKind.video
                            ? Icons.videocam_outlined
                            : Icons.insert_drive_file_outlined,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          payload.fileName?.trim().isNotEmpty == true
                              ? payload.fileName!.trim()
                              : '附件',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                Text(
                  downloading ? '下载中' : '点击下载',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatBytes(payload.originalSize)} · 已加密',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                if (downloading) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(value: progress),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageThumbnail extends StatelessWidget {
  const _ImageThumbnail({
    required this.bytes,
    required this.size,
    required this.tag,
    required this.onTap,
  });

  final Uint8List bytes;
  final Size size;
  final String tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size.width,
      height: size.height,
      child: GestureDetector(
        onTap: onTap,
        child: Hero(
          tag: tag,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.memory(
              bytes,
              width: size.width,
              height: size.height,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}

class _StickerPlaceholder extends StatelessWidget {
  const _StickerPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.square(
      dimension: 160,
      child: Center(
        child: SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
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
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.94, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return Opacity(
          opacity: value.clamp(0, 1),
          child: Transform.scale(scale: value, child: child),
        );
      },
      child: Image.memory(
        bytes,
        width: 160,
        height: 160,
        fit: BoxFit.contain,
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({
    required this.name,
    required this.meta,
    required this.onTap,
  });

  final String name;
  final String meta;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => unawaited(onTap()),
        child: Ink(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.insert_drive_file_outlined,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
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
  }
}

class _ImageViewerPage extends StatelessWidget {
  const _ImageViewerPage({
    required this.bytes,
    required this.tag,
  });

  final Uint8List bytes;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4,
              child: Center(
                child: Hero(
                  tag: tag,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 4),
          SelectableText(value),
        ],
      ),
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

String _attachmentTypeText(AttachmentKind kind) {
  return switch (kind) {
    AttachmentKind.image => '图片',
    AttachmentKind.video => '视频',
    AttachmentKind.sticker => '表情包',
    AttachmentKind.file => '文件',
  };
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
