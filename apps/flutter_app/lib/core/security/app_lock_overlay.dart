import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/session_controller.dart';
import 'app_lock_controller.dart';

class AppLockOverlay extends ConsumerStatefulWidget {
  const AppLockOverlay({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppLockOverlay> createState() => _AppLockOverlayState();
}

class _AppLockOverlayState extends ConsumerState<AppLockOverlay> {
  final _secretController = TextEditingController();
  final _pattern = <int>[];
  bool _biometricTriedOnce = false;
  String? _error;

  @override
  void dispose() {
    _secretController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(appLockControllerProvider);
    final authenticated = ref.watch(sessionControllerProvider).isAuthenticated;
    if (!lockState.loaded ||
        !authenticated ||
        !lockState.settings.enabled ||
        !lockState.locked) {
      _biometricTriedOnce = false;
      return widget.child;
    }
    if (!_biometricTriedOnce &&
        lockState.settings.biometricEnabled &&
        lockState.biometricsAvailable) {
      _biometricTriedOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_unlockWithBiometrics());
        }
      });
    }

    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              isDark ? const Color(0xFF151820) : const Color(0xFFEFF5FF),
              isDark ? const Color(0xFF0B0D10) : const Color(0xFFF7F8FB),
            ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Card(
                  elevation: 0,
                  color: scheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: _UnlockPanel(
                      controller: _secretController,
                      pattern: _pattern,
                      error: _error,
                      lockState: lockState,
                      onPatternChanged: (next) {
                        setState(() {
                          _pattern
                            ..clear()
                            ..addAll(next);
                          _error = null;
                        });
                      },
                      onAppendDigit: _appendDigit,
                      onBackspaceDigit: _backspaceDigit,
                      onClearDigit: _clearDigits,
                      onUnlock: _unlock,
                      onBiometricUnlock: _unlockWithBiometrics,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _unlock() async {
    final type = ref.read(appLockControllerProvider).settings.credentialType;
    final secret = type == AppLockCredentialType.pattern
        ? _pattern.join('-')
        : _secretController.text;
    final ok =
        await ref.read(appLockControllerProvider.notifier).unlockWithSecret(
              secret,
            );
    if (!mounted) return;
    if (ok) {
      _secretController.clear();
      setState(() {
        _pattern.clear();
        _error = null;
      });
      return;
    }
    final nextState = ref.read(appLockControllerProvider);
    if (nextState.destroyed) {
      setState(() => _error = '本机数据已销毁，并已退出账号');
      return;
    }
    setState(() {
      _error =
          '解锁失败。已失败 ${nextState.failureCount}/${nextState.settings.failureThreshold} 次';
    });
  }

  Future<void> _unlockWithBiometrics() async {
    final ok = await ref
        .read(appLockControllerProvider.notifier)
        .unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _error = ok ? null : '生物识别未通过或设备不支持';
    });
  }

  void _appendDigit(String digit) {
    final settings = ref.read(appLockControllerProvider).settings;
    final maxLen = switch (settings.credentialType) {
      AppLockCredentialType.fourDigitPin => 4,
      AppLockCredentialType.sixDigitPin => 6,
      AppLockCredentialType.customDigitPin => settings.customPinLength,
      _ => 32,
    };
    if (_secretController.text.length >= maxLen) return;
    setState(() {
      _secretController.text = '${_secretController.text}$digit';
      _error = null;
    });
    if (_secretController.text.length == maxLen &&
        (settings.credentialType == AppLockCredentialType.fourDigitPin ||
            settings.credentialType == AppLockCredentialType.sixDigitPin ||
            settings.credentialType == AppLockCredentialType.customDigitPin)) {
      unawaited(_unlock());
    }
  }

  void _backspaceDigit() {
    if (_secretController.text.isEmpty) return;
    setState(() {
      _secretController.text = _secretController.text
          .substring(0, _secretController.text.length - 1);
      _error = null;
    });
  }

  void _clearDigits() {
    if (_secretController.text.isEmpty) return;
    setState(() {
      _secretController.clear();
      _error = null;
    });
  }
}

class _UnlockPanel extends StatelessWidget {
  const _UnlockPanel({
    required this.controller,
    required this.pattern,
    required this.error,
    required this.lockState,
    required this.onPatternChanged,
    required this.onAppendDigit,
    required this.onBackspaceDigit,
    required this.onClearDigit,
    required this.onUnlock,
    required this.onBiometricUnlock,
  });

  final TextEditingController controller;
  final List<int> pattern;
  final String? error;
  final AppLockState lockState;
  final ValueChanged<List<int>> onPatternChanged;
  final ValueChanged<String> onAppendDigit;
  final VoidCallback onBackspaceDigit;
  final VoidCallback onClearDigit;
  final Future<void> Function() onUnlock;
  final Future<void> Function() onBiometricUnlock;

  @override
  Widget build(BuildContext context) {
    final settings = lockState.settings;
    final isPattern = settings.credentialType == AppLockCredentialType.pattern;
    final isPin =
        settings.credentialType == AppLockCredentialType.fourDigitPin ||
            settings.credentialType == AppLockCredentialType.sixDigitPin ||
            settings.credentialType == AppLockCredentialType.customDigitPin;
    final expectedPinLength = switch (settings.credentialType) {
      AppLockCredentialType.fourDigitPin => 4,
      AppLockCredentialType.sixDigitPin => 6,
      AppLockCredentialType.customDigitPin => settings.customPinLength,
      _ => 0,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(
              Icons.lock_outline,
              size: 34,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          '应用已锁定',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        Text(
          '请输入应用锁密码继续使用',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 24),
        if (isPattern)
          PatternPad(
            selected: pattern,
            onChanged: onPatternChanged,
          )
        else if (!isPin)
          TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            keyboardType: _keyboardType(settings.credentialType),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(onUnlock()),
            decoration: InputDecoration(
              labelText: _secretLabel(settings.credentialType),
              prefixIcon: const Icon(Icons.password_outlined),
            ),
          ),
        if (isPin) ...[
          _PinDots(
            expectedLength: expectedPinLength,
            currentLength: controller.text.length,
          ),
          const SizedBox(height: 12),
          _PinPad(
            onDigit: onAppendDigit,
            onBackspace: onBackspaceDigit,
            onClear: onClearDigit,
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
        if (!isPin)
          FilledButton.icon(
            onPressed: onUnlock,
            icon: const Icon(Icons.lock_open_outlined),
            label: const Text('解锁'),
          ),
        if (settings.biometricEnabled && lockState.biometricsAvailable) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onBiometricUnlock,
            icon: const Icon(Icons.fingerprint),
            label: const Text('使用生物识别'),
          ),
        ],
      ],
    );
  }

  TextInputType _keyboardType(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin ||
      AppLockCredentialType.sixDigitPin ||
      AppLockCredentialType.customDigitPin =>
        TextInputType.number,
      AppLockCredentialType.pattern => TextInputType.none,
      AppLockCredentialType.password => TextInputType.visiblePassword,
    };
  }

  String _secretLabel(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin => '4 位数字 PIN',
      AppLockCredentialType.sixDigitPin => '6 位数字 PIN',
      AppLockCredentialType.customDigitPin => '自定义数字 PIN',
      AppLockCredentialType.pattern => '图案 PIN',
      AppLockCredentialType.password => '混合密码',
    };
  }
}

class PatternPad extends StatelessWidget {
  const PatternPad({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final List<int> selected;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest.shortestSide;
          final centers = List<Offset>.generate(9, (index) {
            final row = index ~/ 3;
            final col = index % 3;
            return Offset(
              size * (col + 0.5) / 3,
              size * (row + 0.5) / 3,
            );
          });
          var dragNext = List<int>.of(selected);
          void addFromPosition(Offset position) {
            final radius = size / 7;
            for (var index = 0; index < centers.length; index += 1) {
              if ((centers[index] - position).distance <= radius &&
                  !dragNext.contains(index)) {
                dragNext = [...dragNext, index];
                onChanged(dragNext);
                return;
              }
            }
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (details) => addFromPosition(details.localPosition),
            onPanUpdate: (details) => addFromPosition(details.localPosition),
            onTapUp: (details) => addFromPosition(details.localPosition),
            child: CustomPaint(
              painter: _PatternPadPainter(
                centers: centers,
                selected: selected,
                activeColor: scheme.primary,
                inactiveColor: scheme.surfaceContainerHighest,
                lineColor: scheme.primary,
                textColor: scheme.onPrimary,
                inactiveTextColor: scheme.onSurfaceVariant,
              ),
              size: Size.square(size),
            ),
          );
        },
      ),
    );
  }
}

class _PatternPadPainter extends CustomPainter {
  const _PatternPadPainter({
    required this.centers,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.lineColor,
    required this.textColor,
    required this.inactiveTextColor,
  });

  final List<Offset> centers;
  final List<int> selected;
  final Color activeColor;
  final Color inactiveColor;
  final Color lineColor;
  final Color textColor;
  final Color inactiveTextColor;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 13;
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (var index = 0; index < selected.length - 1; index += 1) {
      canvas.drawLine(
        centers[selected[index]],
        centers[selected[index + 1]],
        linePaint,
      );
    }
    for (var index = 0; index < centers.length; index += 1) {
      final active = selected.contains(index);
      canvas.drawCircle(
        centers[index],
        radius,
        Paint()..color = active ? activeColor : inactiveColor,
      );
      final textPainter = TextPainter(
        text: TextSpan(
          text: '${index + 1}',
          style: TextStyle(
            color: active ? textColor : inactiveTextColor,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        centers[index] - Offset(textPainter.width / 2, textPainter.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPadPainter oldDelegate) {
    return true;
  }
}

class _PinDots extends StatelessWidget {
  const _PinDots({
    required this.expectedLength,
    required this.currentLength,
  });

  final int expectedLength;
  final int currentLength;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        expectedLength,
        (index) => Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                index < currentLength ? scheme.primary : scheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _PinPad extends StatelessWidget {
  const _PinPad({
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 3,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.6,
      children: [
        for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
          FilledButton(
            onPressed: () => onDigit(d),
            child: Text(d),
          ),
        OutlinedButton(onPressed: onClear, child: const Text('清空')),
        FilledButton(onPressed: () => onDigit('0'), child: const Text('0')),
        IconButton.filledTonal(
          onPressed: onBackspace,
          icon: const Icon(Icons.backspace_outlined),
        ),
      ],
    );
  }
}
