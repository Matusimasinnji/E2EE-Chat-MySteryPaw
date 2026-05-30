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
      return widget.child;
    }

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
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
                      onUnlock: _unlock,
                      onBiometricUnlock: _unlockWithBiometrics,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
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
}

class _UnlockPanel extends StatelessWidget {
  const _UnlockPanel({
    required this.controller,
    required this.pattern,
    required this.error,
    required this.lockState,
    required this.onPatternChanged,
    required this.onUnlock,
    required this.onBiometricUnlock,
  });

  final TextEditingController controller;
  final List<int> pattern;
  final String? error;
  final AppLockState lockState;
  final ValueChanged<List<int>> onPatternChanged;
  final Future<void> Function() onUnlock;
  final Future<void> Function() onBiometricUnlock;

  @override
  Widget build(BuildContext context) {
    final settings = lockState.settings;
    final isPattern = settings.credentialType == AppLockCredentialType.pattern;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.lock_outline,
          size: 48,
          color: Theme.of(context).colorScheme.primary,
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
        else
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
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 16),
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
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 18,
          crossAxisSpacing: 18,
        ),
        itemCount: 9,
        itemBuilder: (context, index) {
          final active = selected.contains(index);
          return IconButton.filledTonal(
            style: IconButton.styleFrom(
              backgroundColor:
                  active ? scheme.primaryContainer : scheme.surfaceContainer,
            ),
            onPressed: () {
              final next = List<int>.of(selected);
              if (active) {
                next.remove(index);
              } else {
                next.add(index);
              }
              onChanged(next);
            },
            icon: Text('${index + 1}'),
          );
        },
      ),
    );
  }
}
