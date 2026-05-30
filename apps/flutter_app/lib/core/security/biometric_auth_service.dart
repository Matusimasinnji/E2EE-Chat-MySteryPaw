import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

class BiometricAuthService {
  const BiometricAuthService();

  Future<List<String>> availableBiometrics() async {
    try {
      final auth = LocalAuthentication();
      final canCheck = await auth.canCheckBiometrics;
      final isSupported = await auth.isDeviceSupported();
      if (!canCheck && !isSupported) return const [];
      final types = await auth.getAvailableBiometrics();
      return types.map(_typeLabel).toSet().toList(growable: false);
    } on MissingPluginException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> authenticate({required String reason}) async {
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
          sensitiveTransaction: true,
        ),
      );
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  String _typeLabel(BiometricType type) {
    return switch (type) {
      BiometricType.face => '面容',
      BiometricType.fingerprint => '指纹',
      BiometricType.iris => '虹膜',
      _ => '系统生物识别',
    };
  }
}
