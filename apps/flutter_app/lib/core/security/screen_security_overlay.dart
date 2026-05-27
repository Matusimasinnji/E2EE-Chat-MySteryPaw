import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'screen_security_controller.dart';
import 'screen_security_provider.dart';

class ScreenSecurityOverlay extends StatefulWidget {
  const ScreenSecurityOverlay({required this.child, super.key});

  final Widget child;

  @override
  State<ScreenSecurityOverlay> createState() => _ScreenSecurityOverlayState();
}

class _ScreenSecurityOverlayState extends State<ScreenSecurityOverlay>
    with WidgetsBindingObserver {
  StreamSubscription<ScreenSecurityEvent>? _sub;
  Timer? _t;
  bool _captured = false, _shot = false, _bg = false;

  bool get _mask => _captured || _shot || _bg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = ScreenSecurityController.instance.events.listen((e) {
      if (!mounted) return;
      if (e == ScreenSecurityEvent.screenshot) {
        _t?.cancel();
        setState(() => _shot = true);
        _t = Timer(const Duration(seconds: 5), () {
          if (mounted) setState(() => _shot = false);
        });
      } else if (e == ScreenSecurityEvent.captureStarted) {
        setState(() => _captured = true);
      } else {
        setState(() => _captured = false);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final b = state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
    if (b != _bg && mounted) setState(() => _bg = b);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final screenProtectionEnabled =
            ref.watch(screenProtectionEnabledProvider);
        final shouldShowMask = screenProtectionEnabled && _mask;

        return Stack(
          children: [
            widget.child,
            if (shouldShowMask)
              const Positioned.fill(
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '敏感内容已隐藏',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 10),
                          Text(
                            '当前页面受到屏幕保护。录屏、投屏或后台预览期间不会显示敏感内容。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFE5E7EB),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
