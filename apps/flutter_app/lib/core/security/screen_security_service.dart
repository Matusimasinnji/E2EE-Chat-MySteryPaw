import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:screen_protector/screen_protector.dart';

class ScreenSecurityService {
  const ScreenSecurityService._();
  static Future<void> enableSecureMode() async {
    if (!Platform.isIOS && !Platform.isAndroid) return;
    try {
      await ScreenProtector.protectDataLeakageWithBlur();
      await ScreenProtector.preventScreenshotOn();
    } catch (error, stackTrace) {
      debugPrint('enableSecureMode failed: $error');
      debugPrint('$stackTrace');
    }
  }

  static Future<void> disableSecureMode() async {
    if (!Platform.isIOS && !Platform.isAndroid) return;
    try {
      await ScreenProtector.preventScreenshotOff();
      await ScreenProtector.protectDataLeakageWithBlurOff();
    } catch (error, stackTrace) {
      debugPrint('disableSecureMode failed: $error');
      debugPrint('$stackTrace');
    }
  }

  static Future<bool> isRecording() async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    try {
      return await ScreenProtector.isRecording();
    } catch (error, stackTrace) {
      debugPrint('isRecording failed: $error');
      debugPrint('$stackTrace');
      return false;
    }
  }
}
