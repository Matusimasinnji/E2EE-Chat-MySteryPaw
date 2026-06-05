import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';
import 'app_strings.dart';

final appLanguageControllerProvider =
    StateNotifierProvider<AppLanguageController, AppLanguage>(
  (ref) => AppLanguageController(),
);

final appStringsProvider = Provider<AppStrings>((ref) {
  final language = ref.watch(appLanguageControllerProvider);
  return AppStrings(language);
});

class AppLanguageController extends StateNotifier<AppLanguage> {
  AppLanguageController({
    SharedPreferences? preferences,
    AppLanguage initialLanguage = AppLanguage.simplifiedChinese,
  })  : _preferences = preferences,
        super(initialLanguage);

  final SharedPreferences? _preferences;

  Future<void> setLanguage(AppLanguage next) async {
    if (state == next) return;
    state = next;
    await _preferences?.setString(appLanguagePreferenceKey, next.code);
  }
}
