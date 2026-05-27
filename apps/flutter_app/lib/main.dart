import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/network/dio_factory.dart';
import 'core/network/session_cookie_store.dart';
import 'core/security/screen_security_controller.dart';
import 'core/security/screen_security_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ScreenSecurityController.instance.initialize();
  final sessionCookieStore = await createSessionCookieStore();

  runApp(
    ProviderScope(
      overrides: [
        sessionCookieStoreProvider.overrideWithValue(sessionCookieStore),
      ],
      child: const ScreenSecurityOverlay(child: E2EEChatApp()),
    ),
  );
}
