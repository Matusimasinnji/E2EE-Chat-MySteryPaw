import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/session_controller.dart';
import '../core/notifications/local_notification_service.dart';
import '../core/security/app_lock_controller.dart';
import '../core/security/app_lock_overlay.dart';
import '../core/security/privacy_protection_controller.dart';
import '../features/conversations/data/conversation_local_settings.dart';
import '../core/sync/message_sync_controller.dart';
import '../config/api_base_url_controller.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/keys/data/device_key_repository.dart';
import '../i18n/app_language.dart';
import '../i18n/app_language_controller.dart';
import 'router.dart';
import 'theme.dart';
import 'theme_mode_controller.dart';

class E2EEChatApp extends ConsumerStatefulWidget {
  const E2EEChatApp({super.key});

  @override
  ConsumerState<E2EEChatApp> createState() => _E2EEChatAppState();
}

class _E2EEChatAppState extends ConsumerState<E2EEChatApp>
    with WidgetsBindingObserver {
  bool _syncControllerStarted = false;
  bool _globalBlurEnabled = true;
  Timer? _appLockTimer;
  DateTime _lastInteractionAt = DateTime.now();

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
        _lastInteractionAt = DateTime.now();
        unawaited(_ensureDeviceKey());
      }
      if (next.isAuthenticated && next.user != null) {
        unawaited(_refreshGlobalBlurPreference(next.user!.id));
        final pendingIntent = ref.read(notificationLaunchIntentProvider);
        if (pendingIntent != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _handleNotificationLaunchIntent(pendingIntent);
          });
        }
      } else if (_globalBlurEnabled != true) {
        setState(() {
          _globalBlurEnabled = true;
        });
        ref
            .read(privacyProtectionControllerProvider.notifier)
            .setGlobalPrivacyBlurEnabled(true);
      }
    }, fireImmediately: true);
    ref.listenManual(appLockControllerProvider, (previous, next) {
      if (previous?.locked == true && !next.locked) {
        _lastInteractionAt = DateTime.now();
      }
      _scheduleAppLockTimer();
    }, fireImmediately: true);
    ref.listenManual(notificationLaunchIntentProvider, (previous, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleNotificationLaunchIntent(next);
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(localNotificationServiceProvider).initialize());
      unawaited(ref.read(appLockControllerProvider.notifier).load());
      unawaited(_loadConfigAndRestoreSession());
    });
  }

  @override
  void dispose() {
    _appLockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _lockIfIdleTimeoutPassed();
    }
  }

  void _recordInteraction() {
    final lockState = ref.read(appLockControllerProvider);
    if (!lockState.settings.enabled || lockState.locked) return;
    _lastInteractionAt = DateTime.now();
    _scheduleAppLockTimer();
  }

  void _scheduleAppLockTimer() {
    _appLockTimer?.cancel();
    final lockState = ref.read(appLockControllerProvider);
    if (!lockState.loaded ||
        !lockState.settings.enabled ||
        lockState.locked ||
        !ref.read(sessionControllerProvider).isAuthenticated) {
      return;
    }
    final timeout = Duration(seconds: lockState.settings.idleTimeoutSeconds);
    final elapsed = DateTime.now().difference(_lastInteractionAt);
    final remaining = timeout - elapsed;
    if (remaining <= Duration.zero) {
      unawaited(ref.read(appLockControllerProvider.notifier).lock());
      return;
    }
    _appLockTimer = Timer(remaining, () {
      unawaited(ref.read(appLockControllerProvider.notifier).lock());
    });
  }

  void _lockIfIdleTimeoutPassed() {
    final lockState = ref.read(appLockControllerProvider);
    if (!lockState.loaded ||
        !lockState.settings.enabled ||
        lockState.locked ||
        !ref.read(sessionControllerProvider).isAuthenticated) {
      return;
    }
    final timeout = Duration(seconds: lockState.settings.idleTimeoutSeconds);
    if (DateTime.now().difference(_lastInteractionAt) >= timeout) {
      unawaited(ref.read(appLockControllerProvider.notifier).lock());
    } else {
      _scheduleAppLockTimer();
    }
  }

  Future<void> _refreshGlobalBlurPreference(String userId) async {
    final enabled = await ref
        .read(conversationLocalSettingsProvider)
        .globalPrivacyBlurEnabled(userId);
    if (!mounted) return;
    if (_globalBlurEnabled == enabled) return;
    setState(() {
      _globalBlurEnabled = enabled;
    });
    ref
        .read(privacyProtectionControllerProvider.notifier)
        .setGlobalPrivacyBlurEnabled(enabled);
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

  void _handleNotificationLaunchIntent(NotificationLaunchIntent intent) {
    if (!mounted) return;
    if (!ref.read(sessionControllerProvider).isAuthenticated) {
      return;
    }
    final router = ref.read(routerProvider);
    if (intent.type == 'new_message' &&
        intent.conversationId != null &&
        intent.conversationId!.isNotEmpty) {
      router.go('/chats/${Uri.encodeComponent(intent.conversationId!)}');
    } else {
      router.go('/chats');
    }
    ref.read(notificationLaunchIntentProvider.notifier).state = null;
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
    final strings = ref.watch(appStringsProvider);
    final privacyState = ref.watch(privacyProtectionControllerProvider);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _recordInteraction(),
      onPointerSignal: (_) => _recordInteraction(),
      child: MaterialApp.router(
        title: strings.appTitle,
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(brightness: Brightness.light),
        darkTheme: buildAppTheme(brightness: Brightness.dark),
        themeMode: themeMode,
        supportedLocales: AppLanguage.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
        builder: (context, child) {
          final content = child ?? const SizedBox.shrink();
          final protectedContent = Stack(
            children: [
              content,
              if (privacyState.effectiveMaskVisible)
                const Positioned.fill(child: PrivacyBlurOverlay()),
            ],
          );
          return AppLockOverlay(child: protectedContent);
        },
      ),
    );
  }
}
