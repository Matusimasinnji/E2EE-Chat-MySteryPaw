import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/network/dio_factory.dart';
import 'core/network/session_cookie_store.dart';
import 'core/security/screen_security_controller.dart';
import 'i18n/app_language.dart';
import 'i18n/app_language_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ScreenSecurityController.instance.initialize();
  final preferences = await SharedPreferences.getInstance();
  final savedLanguage = AppLanguage.fromCode(
    preferences.getString(appLanguagePreferenceKey),
  );
  final initialLanguage = savedLanguage ??
      AppLanguage.resolve(WidgetsBinding.instance.platformDispatcher.locale);
  final sessionCookieStore = await createSessionCookieStore();

  runApp(
    ProviderScope(
      overrides: [
        sessionCookieStoreProvider.overrideWithValue(sessionCookieStore),
        appLanguageControllerProvider.overrideWith(
          (ref) => AppLanguageController(
            preferences: preferences,
            initialLanguage: initialLanguage,
          ),
        ),
      ],
      child: const E2EEChatApp(),
    ),
  );
}
