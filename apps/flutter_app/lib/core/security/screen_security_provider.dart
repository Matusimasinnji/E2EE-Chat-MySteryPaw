import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/conversations/data/models/conversation_models.dart';
import '../network/dio_factory.dart';

const _screenProtectionKey = 'screen_protection_enabled';

final screenProtectionEnabledProvider =
    StateNotifierProvider<ScreenProtectionNotifier, bool>((ref) {
  return ScreenProtectionNotifier(ref);
});

/// Events from screen security (screenshot, capture started/stopped)
final screenSecurityEventProvider = StreamProvider<ScreenSecurityNotification>((ref) {
  return ref.watch(screenProtectionNotifierProvider).eventStream;
});

final screenProtectionNotifierProvider =
    Provider<ScreenProtectionNotifier>((ref) {
  return ScreenProtectionNotifier(ref);
});

class ScreenSecurityNotification {
  final ScreenSecurityEventType type;
  final DateTime timestamp;

  ScreenSecurityNotification({
    required this.type,
    required this.timestamp,
  });
}

enum ScreenSecurityEventType { screenshot, captureStarted, captureStopped }

class ScreenProtectionNotifier extends StateNotifier<bool> {
  final Ref _ref;
  final StreamController<ScreenSecurityNotification> _eventController =
      StreamController<ScreenSecurityNotification>.broadcast();
  
  Stream<ScreenSecurityNotification> get eventStream => _eventController.stream;

  ScreenProtectionNotifier(this._ref) : super(true) {
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_screenProtectionKey) ?? true;
      state = enabled;
    } catch (e) {
      state = true;
    }
  }

  Future<void> toggle(bool enabled) async {
    final previousState = state;
    state = enabled;
    
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_screenProtectionKey, enabled);
    } catch (e) {
      // Rollback on error
      state = previousState;
      rethrow;
    }
  }

  /// 通知对方有截屏事件
  Future<void> notifyScreenshotEvent(String conversationId) async {
    try {
      _eventController.add(
        ScreenSecurityNotification(
          type: ScreenSecurityEventType.screenshot,
          timestamp: DateTime.now(),
        ),
      );
      
      // 发送截屏事件到服务器
      await _ref.read(dioProvider).post(
        '/api/conversations/$conversationId/screenshot-notification',
        data: {
          'timestamp': DateTime.now().toIso8601String(),
        },
      );
    } catch (e) {
      // Log error but don't throw
      print('Failed to notify screenshot: $e');
    }
  }

  /// 通知对方屏幕录制开始
  Future<void> notifyCaptureStarted() async {
    _eventController.add(
      ScreenSecurityNotification(
        type: ScreenSecurityEventType.captureStarted,
        timestamp: DateTime.now(),
      ),
    );
  }

  /// 通知对方屏幕录制停止
  Future<void> notifyCaptureStopped() async {
    _eventController.add(
      ScreenSecurityNotification(
        type: ScreenSecurityEventType.captureStopped,
        timestamp: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _eventController.close();
    super.dispose();
  }
}
