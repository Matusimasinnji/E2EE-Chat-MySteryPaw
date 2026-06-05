import 'package:flutter/material.dart';

const appLanguagePreferenceKey = 'app.language.v1';

enum AppLanguage {
  simplifiedChinese('zh-Hans'),
  traditionalChinese('zh-Hant'),
  english('en'),
  japanese('ja');

  const AppLanguage(this.code);

  final String code;

  Locale get locale => switch (this) {
        AppLanguage.simplifiedChinese =>
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
        AppLanguage.traditionalChinese =>
          const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
        AppLanguage.english => const Locale('en'),
        AppLanguage.japanese => const Locale('ja'),
      };

  static const supportedLocales = <Locale>[
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    Locale('en'),
    Locale('ja'),
  ];

  static AppLanguage? fromCode(String? code) {
    if (code == null) return null;
    for (final language in AppLanguage.values) {
      if (language.code == code) {
        return language;
      }
    }
    return null;
  }

  static AppLanguage resolve(Locale locale) {
    final languageCode = locale.languageCode.toLowerCase();
    if (languageCode == 'zh') {
      final scriptCode = locale.scriptCode?.toLowerCase();
      final countryCode = locale.countryCode?.toUpperCase();
      if (scriptCode == 'hant' ||
          countryCode == 'TW' ||
          countryCode == 'HK' ||
          countryCode == 'MO') {
        return AppLanguage.traditionalChinese;
      }
      return AppLanguage.simplifiedChinese;
    }
    if (languageCode == 'en') {
      return AppLanguage.english;
    }
    if (languageCode == 'ja') {
      return AppLanguage.japanese;
    }
    return AppLanguage.simplifiedChinese;
  }
}
