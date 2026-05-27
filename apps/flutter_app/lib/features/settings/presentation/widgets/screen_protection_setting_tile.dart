import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/security/screen_security_provider.dart';

class ScreenProtectionSettingTile extends ConsumerStatefulWidget {
  const ScreenProtectionSettingTile({super.key});

  @override
  ConsumerState<ScreenProtectionSettingTile> createState() =>
      _ScreenProtectionSettingTileState();
}

class _ScreenProtectionSettingTileState
    extends ConsumerState<ScreenProtectionSettingTile>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _rotateAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );

    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );

    _rotateAnimation = Tween<double>(begin: 0, end: 0.5).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _playToggleAnimation() {
    _animationController.forward().then((_) {
      _animationController.reverse();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = ref.watch(screenProtectionEnabledProvider);
    final notifier = ref.read(screenProtectionEnabledProvider.notifier);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.light
            ? Colors.white
            : Colors.grey[900],
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        leading: Icon(
          Icons.security,
          color: isEnabled ? Colors.blue : Colors.grey,
        ),
        title: const Text(
          '安全 > 后台保护（全局）',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8.0),
          child: Text(
            isEnabled
                ? '已启用 • 后台切换时显示遮罩'
                : '已禁用 • 后台内容正常显示',
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey[600],
            ),
          ),
        ),
        trailing: _ScreenProtectionToggle(
          isEnabled: isEnabled,
          animationController: _animationController,
          scaleAnimation: _scaleAnimation,
          rotateAnimation: _rotateAnimation,
          onToggle: (value) async {
            _playToggleAnimation();
            await notifier.toggle(value);
          },
        ),
      ),
    );
  }
}

class _ScreenProtectionToggle extends StatefulWidget {
  final bool isEnabled;
  final AnimationController animationController;
  final Animation<double> scaleAnimation;
  final Animation<double> rotateAnimation;
  final Function(bool) onToggle;

  const _ScreenProtectionToggle({
    required this.isEnabled,
    required this.animationController,
    required this.scaleAnimation,
    required this.rotateAnimation,
    required this.onToggle,
  });

  @override
  State<_ScreenProtectionToggle> createState() =>
      _ScreenProtectionToggleState();
}

class _ScreenProtectionToggleState extends State<_ScreenProtectionToggle> {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        widget.onToggle(!widget.isEnabled);
      },
      child: ScaleTransition(
        scale: widget.scaleAnimation,
        child: Transform.rotate(
          angle: widget.rotateAnimation.value * 3.14159,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            width: 56,
            height: 32,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: widget.isEnabled
                  ? Colors.blue.withOpacity(0.2)
                  : Colors.grey.withOpacity(0.1),
              border: Border.all(
                color:
                    widget.isEnabled ? Colors.blue : Colors.grey[400]!,
                width: 1.5,
              ),
            ),
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                  left: widget.isEnabled ? 26 : 2,
                  top: 2,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.isEnabled ? Colors.blue : Colors.grey,
                      boxShadow: [
                        BoxShadow(
                          color: (widget.isEnabled
                                  ? Colors.blue
                                  : Colors.grey)
                              .withOpacity(0.4),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        widget.isEnabled ? Icons.check : Icons.close,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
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
