import 'dart:async';
import 'package:flutter/services.dart';

enum ScreenSecurityEvent { screenshot, captureStarted, captureStopped }

class ScreenSecurityController {
  ScreenSecurityController._();
  static final ScreenSecurityController instance = ScreenSecurityController._();
  static const MethodChannel _channel =
      MethodChannel('e2ee_chat/screen_security');
  final StreamController<ScreenSecurityEvent> _events =
      StreamController<ScreenSecurityEvent>.broadcast();
  Stream<ScreenSecurityEvent> get events => _events.stream;
  bool _isCaptured = false;
  bool get isCaptured => _isCaptured;

  void initialize() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'userDidTakeScreenshot':
          _events.add(ScreenSecurityEvent.screenshot);
          break;
        case 'screenCaptureChanged':
          final args = call.arguments;
          if (args is Map) {
            final captured = args['isCaptured'] == true;
            _isCaptured = captured;
            _events.add(captured
                ? ScreenSecurityEvent.captureStarted
                : ScreenSecurityEvent.captureStopped);
          }
          break;
      }
    });
    unawaited(refreshCaptureState());
  }

  Future<void> refreshCaptureState() async {
    try {
      final captured = await _channel.invokeMethod<bool>('isCaptured') ?? false;
      if (_isCaptured == captured) return;
      _isCaptured = captured;
      _events.add(captured
          ? ScreenSecurityEvent.captureStarted
          : ScreenSecurityEvent.captureStopped);
    } catch (_) {
      // Some platforms cannot report screen capture state.
    }
  }

  void dispose() {
    _events.close();
  }
}
