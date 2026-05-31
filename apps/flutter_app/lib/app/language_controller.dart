import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final appLanguageProvider =
    StateNotifierProvider<AppLanguageController, AppLanguage>((ref) {
  return AppLanguageController();
});

const supportedAppLocales = <Locale>[
  Locale('zh', 'CN'),
  Locale('en'),
  Locale('ja'),
];

enum AppLanguage {
  system(
    storageCode: 'system',
    nativeName: '跟随系统',
    description: 'System default',
    locale: null,
  ),
  zhHans(
    storageCode: 'zh-CN',
    nativeName: '简体中文',
    description: 'Chinese (Simplified)',
    locale: Locale('zh', 'CN'),
  ),
  en(
    storageCode: 'en',
    nativeName: 'English',
    description: 'English',
    locale: Locale('en'),
  ),
  ja(
    storageCode: 'ja',
    nativeName: '日本語',
    description: 'Japanese',
    locale: Locale('ja'),
  );

  const AppLanguage({
    required this.storageCode,
    required this.nativeName,
    required this.description,
    required this.locale,
  });

  final String storageCode;
  final String nativeName;
  final String description;
  final Locale? locale;

  static AppLanguage fromStorageCode(String? code) {
    return AppLanguage.values.firstWhere(
      (language) => language.storageCode == code,
      orElse: () => AppLanguage.system,
    );
  }
}

class AppLanguageController extends StateNotifier<AppLanguage> {
  AppLanguageController({SharedPreferences? preferences})
      : _preferences = preferences,
        super(AppLanguage.system);

  static const _storageKey = 'app.language';
  SharedPreferences? _preferences;

  Future<void> load() async {
    final preferences = await _ensurePreferences();
    final language =
        AppLanguage.fromStorageCode(preferences.getString(_storageKey));
    if (state != language) {
      state = language;
    }
  }

  Future<void> setLanguage(AppLanguage language) async {
    if (state != language) {
      state = language;
    }
    final preferences = await _ensurePreferences();
    await preferences.setString(_storageKey, language.storageCode);
  }

  Future<SharedPreferences> _ensurePreferences() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }
}
