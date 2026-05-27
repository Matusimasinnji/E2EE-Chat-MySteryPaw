import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screenProtectionKey = 'screen_protection_enabled';

final screenProtectionEnabledProvider =
    StateNotifierProvider<ScreenProtectionNotifier, bool>((ref) {
  return ScreenProtectionNotifier();
});

class ScreenProtectionNotifier extends StateNotifier<bool> {
  ScreenProtectionNotifier() : super(true) {
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_screenProtectionKey) ?? true;
      state = enabled;
    } catch (e) {
      // Fallback to enabled
      state = true;
    }
  }

  Future<void> toggle(bool enabled) async {
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_screenProtectionKey, enabled);
    } catch (e) {
      // Silently fail, state already updated
    }
  }
}
