import 'dart:async';

import 'package:flutter_app/core/sync/message_sync_controller.dart';
import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_app/core/notifications/local_notification_service.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

SyncPayload payload({int serverTime = 1}) {
  return SyncPayload(
    serverTime: serverTime,
    conversations: const [],
    messages: const [],
    hasMore: false,
  );
}

CiphertextMessage message({
  required String id,
  required String conversationId,
  required String senderUserId,
}) {
  return CiphertextMessage(
    id: id,
    conversationId: conversationId,
    senderUserId: senderUserId,
    senderDeviceId: 'device-$senderUserId',
    ciphertext: 'ciphertext',
    nonce: 'nonce',
    headerJson: '{}',
    createdAt: DateTime.fromMillisecondsSinceEpoch(1),
  );
}

SyncPayload payloadWithMessages(List<CiphertextMessage> messages) {
  return SyncPayload(
    serverTime: 2,
    conversations: const [],
    messages: messages,
    hasMore: false,
    nextCursor: const {'messages': 2},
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

  test('MessageSyncController accepts realtime interval values', () {
    expect(
      SyncSettings.fromJson(const {'pollingIntervalSeconds': 5})
          .pollingIntervalSeconds,
      5,
    );
    expect(
      SyncSettings.fromJson(const {'pollingIntervalSeconds': 10})
          .pollingIntervalSeconds,
      10,
    );
    expect(
      SyncSettings.fromJson(const {'pollingIntervalSeconds': 300})
          .pollingIntervalSeconds,
      300,
    );
    expect(
      SyncSettings.fromJson(const {'pollingIntervalSeconds': 7})
          .pollingIntervalSeconds,
      30,
    );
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

  test('MessageSyncController notifies incoming messages in background',
      () async {
    final notifications = <NewMessageNotification>[];
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payloadWithMessages([
        message(id: 'm1', conversationId: 'c1', senderUserId: 'peer'),
        message(id: 'm2', conversationId: 'c1', senderUserId: 'peer'),
      ]),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => true,
      currentUserId: () => 'me',
      notifyNewMessages: (notification) async {
        notifications.add(notification);
      },
      observeLifecycle: false,
    );

    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await controller.syncNow();

    expect(notifications, hasLength(1));
    expect(notifications.single.conversationId, 'c1');
    expect(notifications.single.count, 2);
    expect(notifications.single.messageIds, ['m1', 'm2']);
    controller.dispose();
  });

  test('MessageSyncController does not notify messages sent by self', () async {
    final notifications = <NewMessageNotification>[];
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payloadWithMessages([
        message(id: 'm1', conversationId: 'c1', senderUserId: 'me'),
      ]),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => true,
      currentUserId: () => 'me',
      notifyNewMessages: (notification) async {
        notifications.add(notification);
      },
      observeLifecycle: false,
    );

    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await controller.syncNow();

    expect(notifications, isEmpty);
    controller.dispose();
  });

  test('MessageSyncController respects notification disabled setting',
      () async {
    final notifications = <NewMessageNotification>[];
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payloadWithMessages([
        message(id: 'm1', conversationId: 'c1', senderUserId: 'peer'),
      ]),
      loadSettings: () async => SyncSettings.defaultSettings.copyWith(
        notificationsEnabled: false,
      ),
      saveSettings: (_) async {},
      isAuthenticated: () => true,
      currentUserId: () => 'me',
      notifyNewMessages: (notification) async {
        notifications.add(notification);
      },
      observeLifecycle: false,
    );

    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await controller.syncNow();

    expect(notifications, isEmpty);
    controller.dispose();
  });

  test('MessageSyncController does not notify when logged out', () async {
    final notifications = <NewMessageNotification>[];
    final controller = MessageSyncController(
      syncRequest: ({since}) async => payloadWithMessages([
        message(id: 'm1', conversationId: 'c1', senderUserId: 'peer'),
      ]),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => false,
      currentUserId: () => 'me',
      notifyNewMessages: (notification) async {
        notifications.add(notification);
      },
      observeLifecycle: false,
    );

    await controller.syncNow();

    expect(notifications, isEmpty);
    controller.dispose();
  });

  test('MessageSyncController does not notify when sync fails', () async {
    final notifications = <NewMessageNotification>[];
    final controller = MessageSyncController(
      syncRequest: ({since}) async => throw StateError('network'),
      loadSettings: () async => SyncSettings.defaultSettings,
      saveSettings: (_) async {},
      isAuthenticated: () => true,
      currentUserId: () => 'me',
      notifyNewMessages: (notification) async {
        notifications.add(notification);
      },
      observeLifecycle: false,
    );

    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await controller.syncNow();

    expect(notifications, isEmpty);
    controller.dispose();
  });
}
