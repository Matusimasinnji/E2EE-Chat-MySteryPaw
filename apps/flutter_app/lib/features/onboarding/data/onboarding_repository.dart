import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final onboardingRepositoryProvider = Provider<OnboardingRepository>((ref) {
  return OnboardingRepository();
});

class OnboardingRepository {
  OnboardingRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _seenKey = 'e2ee.onboarding.seen';
  final FlutterSecureStorage _storage;

  Future<bool> hasSeenOnboarding() async {
    final value = await _storage.read(key: _seenKey);
    return value == '1';
  }

  Future<void> markOnboardingSeen() async {
    await _storage.write(key: _seenKey, value: '1');
  }
}
