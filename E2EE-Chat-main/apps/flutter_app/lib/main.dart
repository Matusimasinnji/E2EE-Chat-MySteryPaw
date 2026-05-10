import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/network/dio_factory.dart';
import 'core/network/session_cookie_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sessionCookieStore = await createSessionCookieStore();

  runApp(
    ProviderScope(
      overrides: [
        sessionCookieStoreProvider.overrideWithValue(sessionCookieStore),
      ],
      child: const E2EEChatApp(),
    ),
  );
}
