import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/session_controller.dart';
import '../core/notifications/local_notification_service.dart';
import '../features/conversations/data/conversation_local_settings.dart';
import '../core/sync/message_sync_controller.dart';
import '../config/api_base_url_controller.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/keys/data/device_key_repository.dart';
import 'router.dart';
import 'theme.dart';
import 'theme_mode_controller.dart';

class E2EEChatApp extends ConsumerStatefulWidget {
  const E2EEChatApp({super.key});

  @override
  ConsumerState<E2EEChatApp> createState() => _E2EEChatAppState();
}

class _E2EEChatAppState extends ConsumerState<E2EEChatApp> with WidgetsBindingObserver {
  bool _syncControllerStarted = false;
  bool _appBlurVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(sessionControllerProvider, (previous, next) {
      if (!next.isAuthenticated && !_syncControllerStarted) {
        return;
      }
      _syncControllerStarted = next.isAuthenticated;
      unawaited(
        ref
            .read(messageSyncControllerProvider.notifier)
            .handleSessionChanged(next.isAuthenticated),
      );
      if (next.isAuthenticated) {
        unawaited(_ensureDeviceKey());
      }
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(localNotificationServiceProvider).initialize());
      unawaited(_loadConfigAndRestoreSession());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    unawaited(() async {
      final enabled = await ref
          .read(conversationLocalSettingsProvider)
          .globalPrivacyBlurEnabled(userId);
      if (!mounted) return;
      final shouldShow = enabled &&
          (state == AppLifecycleState.paused || state == AppLifecycleState.inactive);
      if (_appBlurVisible == shouldShow) return;
      setState(() => _appBlurVisible = shouldShow);
    }());
  }

  Future<void> _loadConfigAndRestoreSession() async {
    await ref.read(apiBaseUrlControllerProvider.notifier).load();
    await _restoreSession();
  }

  Future<void> _ensureDeviceKey() async {
    try {
      final repository = ref.read(deviceKeyRepositoryProvider);
      var record = await repository.readLocalIdentityKey();
      record ??= await repository.generateLocalIdentityKey();
      await repository.uploadPublicIdentityKey();
    } catch (_) {
      // Key management page can surface actionable errors if automatic setup fails.
    }
  }

  Future<void> _restoreSession() async {
    final controller = ref.read(sessionControllerProvider.notifier);
    final hadCachedUser = await controller.restoreCachedUser();
    try {
      final user = await ref.read(authRepositoryProvider).me();
      if (!mounted) {
        return;
      }
      if (user == null) {
        if (!hadCachedUser) {
          await controller.clear();
        }
        return;
      }
      await controller.setAuthenticated(user);
    } catch (_) {
      if (!mounted) {
        return;
      }
      if (!hadCachedUser) {
        await controller.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    final app = MaterialApp.router(
      title: '匿爪',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(brightness: Brightness.light),
      darkTheme: buildAppTheme(brightness: Brightness.dark),
      themeMode: themeMode,
      routerConfig: router,
    );
    if (!_appBlurVisible) return app;
    return Stack(
      children: [
        app,
        const Positioned.fill(
          child: ColoredBox(
            color: Color(0xCC111111),
            child: Center(
              child: Text(
                '隐私保护已开启',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
