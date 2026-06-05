import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screen_security_controller.dart';

const _screenProtectionKey = 'screen_protection_enabled';

final screenProtectionEnabledProvider =
    StateNotifierProvider<ScreenProtectionNotifier, bool>((ref) {
  return ScreenProtectionNotifier();
});

final screenProtectionNotifierProvider =
    Provider<ScreenProtectionNotifier>((ref) {
  return ref.watch(screenProtectionEnabledProvider.notifier);
});

final screenSecurityEventProvider =
    StreamProvider<ScreenSecurityNotification>((ref) {
  return ref.watch(screenProtectionNotifierProvider).eventStream;
});

class ScreenSecurityNotification {
  ScreenSecurityNotification({
    required this.type,
    required this.timestamp,
  });

  final ScreenSecurityEventType type;
  final DateTime timestamp;
}

enum ScreenSecurityEventType { screenshot, captureStarted, captureStopped }

class ScreenProtectionNotifier extends StateNotifier<bool> {
  ScreenProtectionNotifier() : super(true) {
    _initialize();
    _screenSecuritySubscription =
        ScreenSecurityController.instance.events.listen(_forwardEvent);
  }

  final StreamController<ScreenSecurityNotification> _eventController =
      StreamController<ScreenSecurityNotification>.broadcast();
  StreamSubscription<ScreenSecurityEvent>? _screenSecuritySubscription;

  Stream<ScreenSecurityNotification> get eventStream => _eventController.stream;

  Future<void> _initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = prefs.getBool(_screenProtectionKey) ?? true;
    } catch (_) {
      state = true;
    }
  }

  Future<void> toggle(bool enabled) async {
    final previousState = state;
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_screenProtectionKey, enabled);
    } catch (_) {
      state = previousState;
      rethrow;
    }
  }

  Future<void> notifyScreenshotEvent(String conversationId) async {
    _eventController.add(
      ScreenSecurityNotification(
        type: ScreenSecurityEventType.screenshot,
        timestamp: DateTime.now(),
      ),
    );
  }

  Future<void> notifyCaptureStarted() async {
    _eventController.add(
      ScreenSecurityNotification(
        type: ScreenSecurityEventType.captureStarted,
        timestamp: DateTime.now(),
      ),
    );
  }

  Future<void> notifyCaptureStopped() async {
    _eventController.add(
      ScreenSecurityNotification(
        type: ScreenSecurityEventType.captureStopped,
        timestamp: DateTime.now(),
      ),
    );
  }

  void _forwardEvent(ScreenSecurityEvent event) {
    switch (event) {
      case ScreenSecurityEvent.screenshot:
        unawaited(notifyScreenshotEvent(''));
        break;
      case ScreenSecurityEvent.captureStarted:
        unawaited(notifyCaptureStarted());
        break;
      case ScreenSecurityEvent.captureStopped:
        unawaited(notifyCaptureStopped());
        break;
    }
  }

  @override
  void dispose() {
    _screenSecuritySubscription?.cancel();
    _eventController.close();
    super.dispose();
  }
}
