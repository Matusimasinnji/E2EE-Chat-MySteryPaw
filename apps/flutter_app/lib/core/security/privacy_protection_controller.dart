import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/dio_factory.dart';
import '../privacy/privacy_screen_controller.dart';
import 'screen_security_provider.dart';

final privacyProtectionControllerProvider =
    StateNotifierProvider<PrivacyProtectionController, PrivacyProtectionState>(
        (ref) {
  return PrivacyProtectionController(ref);
});

class PrivacyProtectionState {
  const PrivacyProtectionState({
    this.globalPrivacyBlurEnabled = true,
    this.conversationScreenshotProtectionEnabled = false,
    this.isAppBackgrounded = false,
    this.isScreenCaptured = false,
    this.recentScreenshotDetected = false,
  });

  final bool globalPrivacyBlurEnabled;
  final bool conversationScreenshotProtectionEnabled;
  final bool isAppBackgrounded;
  final bool isScreenCaptured;
  final bool recentScreenshotDetected;

  bool get effectiveMaskVisible {
    return (globalPrivacyBlurEnabled && isAppBackgrounded) ||
        (conversationScreenshotProtectionEnabled &&
            (isScreenCaptured || recentScreenshotDetected));
  }

  bool get effectiveNativeSecureScreen {
    return conversationScreenshotProtectionEnabled;
  }

  PrivacyProtectionState copyWith({
    bool? globalPrivacyBlurEnabled,
    bool? conversationScreenshotProtectionEnabled,
    bool? isAppBackgrounded,
    bool? isScreenCaptured,
    bool? recentScreenshotDetected,
  }) {
    return PrivacyProtectionState(
      globalPrivacyBlurEnabled:
          globalPrivacyBlurEnabled ?? this.globalPrivacyBlurEnabled,
      conversationScreenshotProtectionEnabled:
          conversationScreenshotProtectionEnabled ??
              this.conversationScreenshotProtectionEnabled,
      isAppBackgrounded: isAppBackgrounded ?? this.isAppBackgrounded,
      isScreenCaptured: isScreenCaptured ?? this.isScreenCaptured,
      recentScreenshotDetected:
          recentScreenshotDetected ?? this.recentScreenshotDetected,
    );
  }
}

class PrivacyProtectionController
    extends StateNotifier<PrivacyProtectionState> {
  PrivacyProtectionController(this._ref)
      : super(const PrivacyProtectionState()) {
    _screenProtectionEnabled = _ref.read(screenProtectionEnabledProvider);
    _screenSecuritySubscription =
        _ref.read(screenProtectionNotifierProvider).eventStream.listen(
              _handleScreenEvent,
            );
    _ref.listen<bool>(screenProtectionEnabledProvider, (previous, next) {
      _screenProtectionEnabled = next;
      _publish();
    });
  }

  final Ref _ref;
  StreamSubscription<ScreenSecurityNotification>? _screenSecuritySubscription;
  Timer? _screenshotTimer;
  bool _localGlobalBlurEnabled = true;
  bool _screenProtectionEnabled = true;
  bool _conversationScreenshotProtectionEnabled = false;
  bool _lastNativeSecureScreen = false;
  String? _activeConversationId;

  void setActiveConversation(String? conversationId) {
    _activeConversationId = conversationId;
  }

  void setGlobalPrivacyBlurEnabled(bool enabled) {
    _localGlobalBlurEnabled = enabled;
    _publish();
  }

  void setConversationScreenshotProtectionEnabled(bool enabled) {
    _conversationScreenshotProtectionEnabled = enabled;
    _publish();
  }

  void setAppLifecycleState(AppLifecycleState lifecycleState) {
    final backgrounded = lifecycleState == AppLifecycleState.inactive ||
        lifecycleState == AppLifecycleState.paused ||
        lifecycleState == AppLifecycleState.hidden;
    if (state.isAppBackgrounded != backgrounded) {
      state = state.copyWith(isAppBackgrounded: backgrounded);
      _applyNativeSecureScreenIfNeeded();
    }
  }

  Future<void> _handleScreenEvent(ScreenSecurityNotification event) async {
    switch (event.type) {
      case ScreenSecurityEventType.screenshot:
        state = state.copyWith(recentScreenshotDetected: true);
        _screenshotTimer?.cancel();
        _screenshotTimer = Timer(const Duration(seconds: 5), () {
          state = state.copyWith(recentScreenshotDetected: false);
        });
        await notifyScreenshotEvent();
        break;
      case ScreenSecurityEventType.captureStarted:
        state = state.copyWith(isScreenCaptured: true);
        await notifyScreenshotEvent();
        break;
      case ScreenSecurityEventType.captureStopped:
        state = state.copyWith(isScreenCaptured: false);
        break;
    }
    _applyNativeSecureScreenIfNeeded();
  }

  Future<void> notifyScreenshotEvent() async {
    final conversationId = _activeConversationId;
    if (conversationId == null ||
        conversationId.isEmpty ||
        !_conversationScreenshotProtectionEnabled) {
      return;
    }
    try {
      await _ref.read(dioProvider).post(
        '/conversations/$conversationId/screenshot-notification',
        data: {'timestamp': DateTime.now().toIso8601String()},
      );
    } catch (_) {
      // Screenshot notifications are best effort; UI state remains local.
    }
  }

  void _publish() {
    state = state.copyWith(
      globalPrivacyBlurEnabled:
          _localGlobalBlurEnabled && _screenProtectionEnabled,
      conversationScreenshotProtectionEnabled:
          _conversationScreenshotProtectionEnabled && _screenProtectionEnabled,
    );
    _applyNativeSecureScreenIfNeeded();
  }

  void _applyNativeSecureScreenIfNeeded() {
    final next = state.effectiveNativeSecureScreen;
    if (_lastNativeSecureScreen == next) return;
    _lastNativeSecureScreen = next;
    unawaited(PrivacyScreenController.setSecureScreen(next));
  }

  @override
  void dispose() {
    _screenSecuritySubscription?.cancel();
    _screenshotTimer?.cancel();
    unawaited(PrivacyScreenController.setSecureScreen(false));
    super.dispose();
  }
}

class PrivacyBlurOverlay extends StatelessWidget {
  const PrivacyBlurOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface.withValues(alpha: 0.82),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.shield_outlined,
                size: 42,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                '聊天内容已隐藏',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                '隐私保护已开启',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
