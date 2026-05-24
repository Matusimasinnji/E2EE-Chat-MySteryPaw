import 'package:flutter/services.dart';

class PrivacyScreenController {
  const PrivacyScreenController._();

  static const MethodChannel _channel = MethodChannel('e2ee/privacy');

  static Future<bool> setSecureScreen(bool enabled) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'setSecureScreen',
        {'enabled': enabled},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
