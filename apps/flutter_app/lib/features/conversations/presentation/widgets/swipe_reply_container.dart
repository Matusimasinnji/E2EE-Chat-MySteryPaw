import 'package:flutter/material.dart';

class SwipeReplyContainer extends StatefulWidget {
  const SwipeReplyContainer({
    required this.child,
    this.enabled = true,
    this.onReply,
    super.key,
  });

  final Widget child;
  final bool enabled;
  final VoidCallback? onReply;

  @override
  State<SwipeReplyContainer> createState() => _SwipeReplyContainerState();
}

class _SwipeReplyContainerState extends State<SwipeReplyContainer>
    with SingleTickerProviderStateMixin {
  static const double _maxReveal = 72;
  static const double _triggerDistance = 46;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  Animation<double>? _resetAnimation;
  double _offset = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _animateBack() {
    _resetAnimation = Tween<double>(
      begin: _offset,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _controller
      ..reset()
      ..forward();
  }

  @override
  Widget build(BuildContext context) {
    final canReply = widget.enabled && widget.onReply != null;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final animatedOffset =
            _resetAnimation?.value ?? _offset;
        final revealProgress =
            (animatedOffset.abs() / _maxReveal).clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: !canReply
              ? null
              : (details) {
                  final next = (_offset + details.delta.dx).clamp(
                    -_maxReveal,
                    0.0,
                  );
                  if (next == _offset) {
                    return;
                  }
                  setState(() {
                    _offset = next;
                  });
                },
          onHorizontalDragEnd: !canReply
              ? null
              : (_) {
                  final shouldReply = _offset <= -_triggerDistance;
                  if (shouldReply) {
                    widget.onReply?.call();
                  }
                  _animateBack();
                },
          onHorizontalDragCancel: !canReply
              ? null
              : () {
                  _animateBack();
                },
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned(
                left: 12,
                child: Opacity(
                  opacity: revealProgress,
                  child: Transform.scale(
                    scale: 0.9 + (revealProgress * 0.1),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.reply_rounded,
                        size: 18,
                        color: Theme.of(context)
                            .colorScheme
                            .onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(animatedOffset, 0),
                child: child,
              ),
            ],
          ),
        );
      },
      child: widget.child,
    );
  }
}
