import 'package:flutter/services.dart';

class BiometricAuthService {
  const BiometricAuthService();

  static const MethodChannel _channel = MethodChannel('e2ee/biometric_auth');

  Future<List<String>> availableBiometrics() async {
    try {
      final result =
          await _channel.invokeListMethod<String>('availableBiometrics');
      return result ?? const [];
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> authenticate({required String reason}) async {
    try {
      return await _channel.invokeMethod<bool>(
            'authenticate',
            {'reason': reason},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
