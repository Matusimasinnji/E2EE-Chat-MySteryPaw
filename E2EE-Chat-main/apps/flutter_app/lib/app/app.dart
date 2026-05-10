import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/auth/session_controller.dart';
import '../core/sync/message_sync_controller.dart';
import '../features/auth/data/auth_repository.dart';
import 'router.dart';
import 'theme.dart';

class E2EEChatApp extends ConsumerStatefulWidget {
  const E2EEChatApp({super.key});

  @override
  ConsumerState<E2EEChatApp> createState() => _E2EEChatAppState();
}

class _E2EEChatAppState extends ConsumerState<E2EEChatApp> {
  bool _syncControllerStarted = false;

  @override
  void initState() {
    super.initState();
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
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_restoreSession());
    });
  }

  Future<void> _restoreSession() async {
    final controller = ref.read(sessionControllerProvider.notifier);
    try {
      final user = await ref.read(authRepositoryProvider).me();
      if (!mounted) {
        return;
      }
      if (user == null) {
        await controller.clear();
        return;
      }
      await controller.setAuthenticated(user);
    } catch (_) {
      if (!mounted) {
        return;
      }
      await controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'E2EE Chat',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: router,
    );
  }
}
