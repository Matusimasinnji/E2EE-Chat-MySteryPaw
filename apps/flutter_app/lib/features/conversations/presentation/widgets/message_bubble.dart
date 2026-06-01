import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/auth/session_controller.dart';
import '../../data/conversation_local_settings.dart';
import '../../data/conversation_dtos.dart';
import 'swipe_reply_container.dart';

enum MessageBubbleGroupPosition {
  single,
  first,
  middle,
  last,
}

class MessageBubble extends ConsumerStatefulWidget {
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
    this.showTimestamp = true,
    this.groupPosition = MessageBubbleGroupPosition.single,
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
  final bool showTimestamp;
  final MessageBubbleGroupPosition groupPosition;

  @override
  ConsumerState<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends ConsumerState<MessageBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _highlightController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void initState() {
    super.initState();
    if (widget.highlighted) {
      _highlightController.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlighted && !oldWidget.highlighted) {
      _highlightController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _highlightController.dispose();
    super.dispose();
  }

  Future<void> _showDetails(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('消息详情', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              SelectableText('发送时间：${widget.message.createdAt.toLocal()}'),
              const SizedBox(height: 8),
              SelectableText('发送设备 ID：${widget.message.senderDeviceId}'),
              if (widget.message.keyVersion != null) ...[
                const SizedBox(height: 8),
                SelectableText('密钥版本：v${widget.message.keyVersion}'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.recalled && widget.onReply != null)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('引用'),
                onTap: () => Navigator.of(context).pop('reply'),
              ),
            if (!widget.recalled && !widget.loading)
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('复制'),
                onTap: () => Navigator.of(context).pop('copy'),
              ),
            if (!widget.recalled && widget.onRecall != null)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('撤回'),
                onTap: () => Navigator.of(context).pop('recall'),
              ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('详情'),
              onTap: () => Navigator.of(context).pop('details'),
            ),
          ],
        ),
      ),
    );

    if (!context.mounted || action == null) return;
    switch (action) {
      case 'reply':
        widget.onReply?.call();
        break;
      case 'copy':
        await Clipboard.setData(
          ClipboardData(text: widget.recalled ? '消息已撤回' : widget.text),
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('消息已复制')),
          );
        }
        break;
      case 'recall':
        widget.onRecall?.call();
        break;
      case 'details':
        await _showDetails(context);
        break;
    }
  }

  BorderRadius _borderRadius() {
    const large = Radius.circular(18);
    const small = Radius.circular(6);
    switch ((widget.isMine, widget.groupPosition)) {
      case (true, MessageBubbleGroupPosition.single):
        return const BorderRadius.only(
          topLeft: large,
          topRight: large,
          bottomLeft: large,
          bottomRight: small,
        );
      case (true, MessageBubbleGroupPosition.first):
        return const BorderRadius.only(
          topLeft: large,
          topRight: large,
          bottomLeft: large,
          bottomRight: small,
        );
      case (true, MessageBubbleGroupPosition.middle):
        return const BorderRadius.only(
          topLeft: large,
          topRight: small,
          bottomLeft: large,
          bottomRight: small,
        );
      case (true, MessageBubbleGroupPosition.last):
        return const BorderRadius.only(
          topLeft: large,
          topRight: small,
          bottomLeft: large,
          bottomRight: large,
        );
      case (false, MessageBubbleGroupPosition.single):
        return const BorderRadius.only(
          topLeft: large,
          topRight: large,
          bottomLeft: small,
          bottomRight: large,
        );
      case (false, MessageBubbleGroupPosition.first):
        return const BorderRadius.only(
          topLeft: large,
          topRight: large,
          bottomLeft: small,
          bottomRight: large,
        );
      case (false, MessageBubbleGroupPosition.middle):
        return const BorderRadius.only(
          topLeft: small,
          topRight: large,
          bottomLeft: small,
          bottomRight: large,
        );
      case (false, MessageBubbleGroupPosition.last):
        return const BorderRadius.only(
          topLeft: small,
          topRight: large,
          bottomLeft: large,
          bottomRight: large,
        );
    }
  }

  String _timeText() {
    final local = widget.message.createdAt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  List<Uri> _links() {
    final matches = RegExp(
      r'''(?:(?:https?://)?(?:[a-zA-Z0-9-]+\.)+[a-zA-Z]{2,})(?::\d{2,5})?(?:/[^\s<>"'，。！？、]*)?''',
    ).allMatches(widget.text).take(3);
    return [
      for (final match in matches)
        if (_normalizeLink(match.group(0) ?? '') case final uri?) uri,
    ];
  }

  Uri? _normalizeLink(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final raw = trimmed.startsWith(RegExp(r'https?://', caseSensitive: false))
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  Future<void> _openLink(BuildContext context, Uri uri) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    final settings = userId == null
        ? const ChatLinkSettings()
        : await ref.read(chatLinkSettingsProvider(userId).future);
    if (!context.mounted) return;

    var target = uri;
    if (settings.forceHttps && target.scheme != 'https') {
      target = target.replace(scheme: 'https');
    }
    if (target.scheme != 'https') {
      final allowed = await _confirmNonHttps(context, target);
      if (!allowed || !context.mounted) return;
    }

    final mode = settings.openMode == ChatLinkOpenMode.askEveryTime
        ? await _askOpenMode(context, target)
        : settings.openMode;
    if (mode == null || !context.mounted) return;
    await _launchLink(context, target, mode);
  }

  Future<bool> _confirmNonHttps(BuildContext context, Uri uri) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('非 HTTPS 链接'),
            content: SelectableText(
              '即将访问：\n$uri\n\n这个网站不是 HTTPS，传输内容可能被观察或篡改。是否继续打开？',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('继续'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<ChatLinkOpenMode?> _askOpenMode(BuildContext context, Uri uri) {
    return showDialog<ChatLinkOpenMode>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('打开外部网页'),
        content: SelectableText(
          '即将访问：\n$uri\n\n外部网页可能不安全，也可能暴露你的访问行为。请选择打开方式。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(ChatLinkOpenMode.inApp),
            child: const Text('App 内打开'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(ChatLinkOpenMode.externalApplication),
            child: const Text('选择应用打开'),
          ),
        ],
      ),
    );
  }

  Future<void> _launchLink(
    BuildContext context,
    Uri uri,
    ChatLinkOpenMode mode,
  ) async {
    final launchMode = switch (mode) {
      ChatLinkOpenMode.inApp => LaunchMode.inAppBrowserView,
      ChatLinkOpenMode.externalApplication ||
      ChatLinkOpenMode.askEveryTime =>
        LaunchMode.externalApplication,
    };
    final ok = await launchUrl(uri, mode: launchMode);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开链接')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final maxWidth = math.min(MediaQuery.sizeOf(context).width * 0.64, 460.0);

    final bubbleColor = widget.loading
        ? theme.colorScheme.surfaceContainerHighest
        : widget.recalled
            ? theme.colorScheme.surfaceContainerHighest
            : widget.failed
                ? theme.colorScheme.errorContainer
                : widget.placeholder
                    ? theme.colorScheme.surfaceContainerHighest
                    : widget.isMine
                        ? (brightness == Brightness.dark
                            ? const Color(0xFF0A84FF)
                            : const Color(0xFF007AFF))
                        : (brightness == Brightness.dark
                            ? const Color(0xFF2C2C2E)
                            : const Color(0xFFE9E9EB));

    final textColor = widget.loading
        ? theme.colorScheme.onSurfaceVariant
        : widget.recalled
            ? theme.colorScheme.onSurfaceVariant
            : widget.failed
                ? theme.colorScheme.onErrorContainer
                : widget.isMine
                    ? Colors.white
                    : theme.colorScheme.onSurface;

    return SwipeReplyContainer(
      enabled: !widget.recalled && !widget.loading,
      onReply: widget.onReply,
      child: GestureDetector(
        onLongPress: () => _showActions(context),
        child: Align(
          alignment:
              widget.isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: AnimatedBuilder(
              animation: _highlightController,
              builder: (context, child) {
                final pulse = Curves.easeOut.transform(
                  1 - _highlightController.value,
                );
                final overlayOpacity = widget.highlighted ? 0.18 * pulse : 0.0;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: bubbleColor,
                    borderRadius: _borderRadius(),
                  ),
                  child: Stack(
                    children: [
                      if (overlayOpacity > 0)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFD66B)
                                    .withValues(alpha: overlayOpacity),
                                borderRadius: _borderRadius(),
                              ),
                            ),
                          ),
                        ),
                      child!,
                    ],
                  ),
                );
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Column(
                  crossAxisAlignment: widget.isMine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.quotePreview != null &&
                        widget.quotePreview!.isNotEmpty) ...[
                      Container(
                        constraints: BoxConstraints(maxWidth: maxWidth - 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border(
                            left: BorderSide(
                              width: 3,
                              color: widget.isMine
                                  ? Colors.white.withValues(alpha: 0.55)
                                  : theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        child: Text(
                          widget.quotePreview!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: textColor.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (widget.senderName != null && !widget.isMine)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          widget.senderName!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (widget.loading)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else ...[
                      Text(
                        widget.recalled ? '消息已撤回' : widget.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: textColor,
                          fontStyle: widget.recalled
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
                      ),
                      if (!widget.recalled && _links().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        for (final link in _links())
                          _LinkPreviewCard(
                            uri: link,
                            isMine: widget.isMine,
                            onTap: () => _openLink(context, link),
                          ),
                      ],
                      if (widget.showTimestamp) ...[
                        const SizedBox(height: 4),
                        Text(
                          _timeText(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: textColor.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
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

class _LinkPreviewCard extends StatelessWidget {
  const _LinkPreviewCard({
    required this.uri,
    required this.isMine,
    required this.onTap,
  });

  final Uri uri;
  final bool isMine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = isMine ? Colors.white : scheme.onSurface;
    final background = isMine
        ? Colors.white.withValues(alpha: 0.16)
        : scheme.surfaceContainerHighest;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.language_outlined, size: 18, color: foreground),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        uri.host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        uri.toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: foreground.withValues(alpha: 0.76),
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.open_in_new, size: 16, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
