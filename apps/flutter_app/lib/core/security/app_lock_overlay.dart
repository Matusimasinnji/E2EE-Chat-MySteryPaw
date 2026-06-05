import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

import '../auth/session_controller.dart';
import 'app_lock_controller.dart';

class AppLockOverlay extends ConsumerStatefulWidget {
  const AppLockOverlay({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppLockOverlay> createState() => _AppLockOverlayState();
}

class _AppLockOverlayState extends ConsumerState<AppLockOverlay>
    with SingleTickerProviderStateMixin {
  final _secretController = TextEditingController();
  final _pattern = <int>[];
  late final AnimationController _shakeController;
  bool _autoBiometricAttempted = false;
  bool _biometricInFlight = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  @override
  void dispose() {
    _shakeController.dispose();
    _secretController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lockState = ref.watch(appLockControllerProvider);
    final authenticated = ref.watch(sessionControllerProvider).isAuthenticated;
    final locked = lockState.loaded &&
        authenticated &&
        lockState.settings.enabled &&
        lockState.locked;
    if (!locked) {
      _autoBiometricAttempted = false;
      _errorText = null;
      return widget.child;
    }
    final biometricLabel = _preferredBiometricLabel(lockState);
    if (!_autoBiometricAttempted &&
        lockState.settings.biometricEnabled &&
        biometricLabel == '面容') {
      _autoBiometricAttempted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_unlockWithBiometrics(isAutomatic: true));
      });
    }

    return Material(
      color: Colors.black,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(0, constraints.maxHeight - 48),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AnimatedBuilder(
                    animation: _shakeController,
                    builder: (context, child) {
                      final shakeOffset =
                          math.sin(_shakeController.value * math.pi * 6) *
                              (1 - _shakeController.value) *
                              10;
                      return _UnlockPanel(
                        controller: _secretController,
                        pattern: _pattern,
                        lockState: lockState,
                        errorText: _errorText,
                        shakeOffset: shakeOffset,
                        biometricLabel: biometricLabel,
                        biometricBusy: _biometricInFlight,
                        onBiometricUnlock: biometricLabel == null
                            ? null
                            : () => _unlockWithBiometrics(isAutomatic: false),
                        onPatternChanged: (next) {
                          setState(() {
                            _errorText = null;
                            _pattern
                              ..clear()
                              ..addAll(next);
                          });
                        },
                        onAppendDigit: _appendDigit,
                        onBackspaceDigit: _backspaceDigit,
                        onClearDigit: _clearDigits,
                        onSecretChanged: (_) {
                          if (_errorText != null) {
                            setState(() => _errorText = null);
                          }
                        },
                        onUnlock: _unlock,
                      );
                    },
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
        _errorText = null;
        _pattern.clear();
      });
      return;
    }
    final nextState = ref.read(appLockControllerProvider);
    if (nextState.destroyed) {
      setState(() {
        _secretController.clear();
        _pattern.clear();
      });
      return;
    }
    if (_isPinType(type)) {
      _secretController.clear();
    } else if (type == AppLockCredentialType.pattern) {
      _pattern.clear();
    }
    _showSecretError(nextState);
  }

  Future<void> _unlockWithBiometrics({required bool isAutomatic}) async {
    if (_biometricInFlight) return;
    setState(() {
      _biometricInFlight = true;
      if (!isAutomatic) _errorText = null;
    });
    final ok = await ref
        .read(appLockControllerProvider.notifier)
        .unlockWithBiometrics();
    if (!mounted) return;
    setState(() {
      _biometricInFlight = false;
      if (ok) {
        _errorText = null;
        _secretController.clear();
        _pattern.clear();
      } else if (!isAutomatic) {
        _errorText = '生物识别未通过，请输入密码';
      }
    });
  }

  void _showSecretError(AppLockState state) {
    unawaited(HapticFeedback.vibrate());
    unawaited(_shakeController.forward(from: 0));
    final settings = state.settings;
    setState(() {
      _errorText = settings.wipeOnFailuresEnabled
          ? '密码错误 ${state.failureCount}/${settings.failureThreshold}'
          : '密码错误，请重试';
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
      _errorText = null;
      _secretController.text = '${_secretController.text}$digit';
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
      _errorText = null;
      _secretController.text = _secretController.text
          .substring(0, _secretController.text.length - 1);
    });
  }

  void _clearDigits() {
    if (_secretController.text.isEmpty) return;
    setState(() {
      _errorText = null;
      _secretController.clear();
    });
  }

  bool _isPinType(AppLockCredentialType type) {
    return type == AppLockCredentialType.fourDigitPin ||
        type == AppLockCredentialType.sixDigitPin ||
        type == AppLockCredentialType.customDigitPin;
  }

  String? _preferredBiometricLabel(AppLockState state) {
    if (!state.settings.biometricEnabled || !state.biometricsAvailable) {
      return null;
    }
    for (final label in state.availableBiometrics) {
      if (label.contains('面容') || label.toLowerCase().contains('face')) {
        return '面容';
      }
    }
    for (final label in state.availableBiometrics) {
      if (label.contains('指纹') || label.toLowerCase().contains('finger')) {
        return '指纹';
      }
    }
    return state.availableBiometrics.first;
  }
}

class _UnlockPanel extends StatelessWidget {
  const _UnlockPanel({
    required this.controller,
    required this.pattern,
    required this.lockState,
    required this.errorText,
    required this.shakeOffset,
    required this.biometricBusy,
    required this.onPatternChanged,
    required this.onAppendDigit,
    required this.onBackspaceDigit,
    required this.onClearDigit,
    required this.onSecretChanged,
    required this.onUnlock,
    this.biometricLabel,
    this.onBiometricUnlock,
  });

  final TextEditingController controller;
  final List<int> pattern;
  final AppLockState lockState;
  final String? errorText;
  final double shakeOffset;
  final String? biometricLabel;
  final bool biometricBusy;
  final ValueChanged<List<int>> onPatternChanged;
  final ValueChanged<String> onAppendDigit;
  final VoidCallback onBackspaceDigit;
  final VoidCallback onClearDigit;
  final ValueChanged<String> onSecretChanged;
  final Future<void> Function() onUnlock;
  final Future<void> Function()? onBiometricUnlock;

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
          child: Text(
            '应用已锁定',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '请输入应用锁密码以继续使用',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.white70,
              ),
        ),
        const SizedBox(height: 24),
        if (biometricLabel != null) ...[
          FilledButton.icon(
            onPressed: biometricBusy ? null : onBiometricUnlock,
            icon: biometricBusy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    biometricLabel == '指纹'
                        ? Icons.fingerprint
                        : Icons.face_outlined,
                  ),
            label: Text('使用$biometricLabel解锁'),
          ),
          const SizedBox(height: 16),
        ],
        Transform.translate(
          offset: Offset(shakeOffset, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
                  onChanged: onSecretChanged,
                  onSubmitted: (_) => unawaited(onUnlock()),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: _secretLabel(settings.credentialType),
                    labelStyle: const TextStyle(color: Colors.white70),
                    enabledBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(color: Colors.white38),
                    ),
                    focusedBorder: const UnderlineInputBorder(
                      borderSide: BorderSide(color: Colors.white),
                    ),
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
            ],
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 12),
          Text(
            errorText!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
        const SizedBox(height: 16),
        if (!isPin)
          FilledButton(
            onPressed: onUnlock,
            child: const Text('解锁'),
          ),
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
