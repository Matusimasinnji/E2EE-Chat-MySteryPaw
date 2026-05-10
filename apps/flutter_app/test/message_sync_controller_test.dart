import 'dart:async';

import 'package:flutter_app/core/sync/message_sync_controller.dart';
import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_test/flutter_test.dart';

SyncPayload payload({int serverTime = 1}) {
  return SyncPayload(
    serverTime: serverTime,
    conversations: const [],
    messages: const [],
    hasMore: false,
  );
}

void main() {
  test('MessageSyncController start and stop update running state', () async {
    var authenticated = true;
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payload(serverTime: 2),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => authenticated,
      observeLifecycle: false,
    );

    await controller.start();
    expect(controller.isRunning, isTrue);

    controller.stop();
    expect(controller.isRunning, isFalse);
    authenticated = false;
    controller.dispose();
  });

  test('MessageSyncController interval can be modified', () async {
    late SyncSettings saved;
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payload(),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (settings) async => saved = settings,
      isAuthenticated: () => true,
      observeLifecycle: false,
    );

    await controller.setInterval(const Duration(seconds: 5));

    expect(saved.pollingIntervalSeconds, 5);
    expect(controller.state.pollingIntervalSeconds, 5);
    expect(controller.isRunning, isTrue);
    controller.dispose();
  });

  test('MessageSyncController stops polling after logout', () async {
    var authenticated = true;
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payload(),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => authenticated,
      observeLifecycle: false,
    );

    await controller.start();
    authenticated = false;
    await controller.handleSessionChanged(false);

    expect(controller.isRunning, isFalse);
    controller.dispose();
  });

  test('MessageSyncController syncNow does not run concurrent requests',
      () async {
    var calls = 0;
    final completer = Completer<SyncPayload>();
    final controller = MessageSyncController(
      syncRequest: ({since}) {
        calls += 1;
        return completer.future;
      },
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => true,
      observeLifecycle: false,
    );

    final first = controller.syncNow();
    final second = controller.syncNow();
    expect(calls, 1);

    completer.complete(payload());
    await Future.wait([first, second]);

    expect(controller.isSyncing, isFalse);
    controller.dispose();
  });
}
