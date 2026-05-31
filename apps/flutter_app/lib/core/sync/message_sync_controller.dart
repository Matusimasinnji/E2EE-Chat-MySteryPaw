import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/conversations/data/conversation_dtos.dart';
import '../../features/conversations/data/conversation_repository.dart';
import '../auth/session_controller.dart';
import '../notifications/local_notification_service.dart';
import 'sync_settings.dart';
import 'sync_state.dart';

typedef SyncRequest = Future<SyncPayload> Function({int? since});
typedef AuthenticatedReader = bool Function();
typedef CurrentUserIdReader = String? Function();

final syncSettingsStoreProvider = Provider<SyncSettingsStore>((ref) {
  return SecureSyncSettingsStore();
});

final syncSettingsRepositoryProvider = Provider<SyncSettingsRepository>((ref) {
  return SyncSettingsRepository(store: ref.watch(syncSettingsStoreProvider));
});

final syncRequestProvider = Provider<SyncRequest>((ref) {
  final repository = ref.watch(conversationRepositoryProvider);
  return repository.sync;
});

final messageSyncControllerProvider =
    StateNotifierProvider<MessageSyncController, SyncState>((ref) {
  final controller = MessageSyncController(
    syncRequest: ({since}) => ref.read(syncRequestProvider)(since: since),
    loadSettings: () => ref.read(syncSettingsRepositoryProvider).load(),
    saveSettings: (settings) =>
        ref.read(syncSettingsRepositoryProvider).save(settings),
    isAuthenticated: () => ref.read(sessionControllerProvider).isAuthenticated,
    currentUserId: () => ref.read(sessionControllerProvider).user?.id,
    notifyNewMessages: (notification) => ref
        .read(localNotificationServiceProvider)
        .showNewMessages(notification),
  );
  return controller;
});

class MessageSyncController extends StateNotifier<SyncState>
    with WidgetsBindingObserver {
  MessageSyncController({
    required SyncRequest syncRequest,
    required Future<SyncSettings> Function() loadSettings,
    required Future<void> Function(SyncSettings settings) saveSettings,
    required AuthenticatedReader isAuthenticated,
    CurrentUserIdReader? currentUserId,
    Future<void> Function(NewMessageNotification notification)?
        notifyNewMessages,
    bool observeLifecycle = true,
  })  : _syncRequest = syncRequest,
        _loadSettings = loadSettings,
        _saveSettings = saveSettings,
        _isAuthenticated = isAuthenticated,
        _currentUserId = currentUserId,
        _notifyNewMessages = notifyNewMessages,
        _observesLifecycle = observeLifecycle,
        super(const SyncState.initial()) {
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  final SyncRequest _syncRequest;
  final Future<SyncSettings> Function() _loadSettings;
  final Future<void> Function(SyncSettings settings) _saveSettings;
  final AuthenticatedReader _isAuthenticated;
  final CurrentUserIdReader? _currentUserId;
  final Future<void> Function(NewMessageNotification notification)?
      _notifyNewMessages;
  final bool _observesLifecycle;

  Timer? _timer;
  Future<void>? _inFlight;
  DateTime? _lastSyncTriggerAt;
  bool _foreground = true;
  bool _disposed = false;
  bool _backgroundRealtimeSyncEnabled = false;

  bool get isRunning => state.isRunning;

  bool get isSyncing => state.isSyncing;

  Future<void> handleSessionChanged(bool authenticated) async {
    if (authenticated) {
      await start();
    } else {
      stop();
    }
  }

  Future<void> start() async {
    if (!_isAuthenticated()) {
      stop();
      return;
    }

    final settings = await _loadSettings();
    _backgroundRealtimeSyncEnabled = settings.backgroundRealtimeSyncEnabled;
    state = state.copyWith(
      autoSyncEnabled: settings.autoSyncEnabled,
      pollingIntervalSeconds: settings.pollingIntervalSeconds,
      isRunning: settings.autoSyncEnabled,
      syncMode: SyncMode.websocketDegraded,
      lastResult: settings.autoSyncEnabled ? state.lastResult : '自动同步已关闭',
    );

    _scheduleTimer();
    if (settings.autoSyncEnabled && _foreground) {
      unawaited(syncNow());
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    state = state.copyWith(isRunning: false, isSyncing: false);
  }

  Future<void> setInterval(Duration? interval) async {
    final current = await _loadSettings();
    final settings = current.copyWith(
      autoSyncEnabled: interval != null,
      pollingIntervalSeconds:
          interval?.inSeconds ?? state.pollingIntervalSeconds,
    );
    await _saveSettings(settings);
    _backgroundRealtimeSyncEnabled = settings.backgroundRealtimeSyncEnabled;
    state = state.copyWith(
      autoSyncEnabled: settings.autoSyncEnabled,
      pollingIntervalSeconds: settings.pollingIntervalSeconds,
      isRunning: settings.autoSyncEnabled && _isAuthenticated(),
      lastResult: settings.autoSyncEnabled ? state.lastResult : '自动同步已关闭',
    );
    _scheduleTimer();
    if (settings.autoSyncEnabled && _foreground && _isAuthenticated()) {
      unawaited(syncNow());
    }
  }

  Future<void> setPlaintextCacheMode(PlaintextCacheMode mode) async {
    final current = await _loadSettings();
    await _saveSettings(current.copyWith(plaintextCacheMode: mode));
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    final current = await _loadSettings();
    await _saveSettings(current.copyWith(notificationsEnabled: enabled));
  }

  Future<void> setNotificationPrivacyMode(NotificationPrivacyMode mode) async {
    final current = await _loadSettings();
    await _saveSettings(current.copyWith(notificationPrivacyMode: mode));
  }

  Future<void> setBackgroundRealtimeSyncEnabled(bool enabled) async {
    final current = await _loadSettings();
    final settings = current.copyWith(backgroundRealtimeSyncEnabled: enabled);
    await _saveSettings(settings);
    _backgroundRealtimeSyncEnabled = enabled;
    _scheduleTimer();
  }

  Future<void> syncNow() {
    final now = DateTime.now();
    if (_lastSyncTriggerAt != null &&
        now.difference(_lastSyncTriggerAt!) < const Duration(seconds: 2)) {
      return _inFlight ?? Future<void>.value();
    }
    _lastSyncTriggerAt = now;
    if (_inFlight != null) {
      return _inFlight!;
    }
    if (!_isAuthenticated()) {
      stop();
      return Future<void>.value();
    }

    final future = _syncNow();
    _inFlight = future;
    return future.whenComplete(() {
      _inFlight = null;
    });
  }

  Future<void> _syncNow() async {
    state = state.copyWith(isSyncing: true);
    try {
      var cursor = state.lastServerTime;
      final incomingByConversation = <String, List<CiphertextMessage>>{};
      SyncPayload? payload;
      for (var page = 0; page < 20; page += 1) {
        payload = await _syncRequest(since: cursor);
        _collectIncomingMessages(payload.messages, incomingByConversation);
        if (!payload.hasMore) break;
        final nextValues = payload.nextCursor.values
            .where((value) => cursor == null || value > cursor)
            .toList(growable: false);
        if (nextValues.isEmpty) break;
        nextValues.sort();
        cursor = nextValues.first;
      }
      if (!_isAuthenticated() || _disposed) {
        return;
      }
      if (payload == null) {
        return;
      }
      final settings = await _loadSettings();
      _backgroundRealtimeSyncEnabled = settings.backgroundRealtimeSyncEnabled;
      if (!_foreground &&
          settings.notificationsEnabled &&
          incomingByConversation.isNotEmpty) {
        _notifyIncomingMessages(
          incomingByConversation,
          settings,
        );
      }
      final nextServerTime = payload.hasMore
          ? state.lastServerTime
          : payload.nextCursor.values.fold<int?>(
              state.lastServerTime,
              (current, value) =>
                  current == null || value > current ? value : current,
            );
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAt: DateTime.now(),
        lastServerTime: nextServerTime,
        lastResult:
            '同步完成，${payload.conversations.length} 个会话，${payload.messages.length} 条消息',
      );
    } catch (_) {
      if (_disposed) {
        return;
      }
      state = state.copyWith(
        isSyncing: false,
        lastResult: '同步失败，将稍后重试',
      );
    }
  }

  void _scheduleTimer() {
    _timer?.cancel();
    _timer = null;
    if (!state.isRunning) {
      return;
    }

    Duration? effectiveInterval;
    if (!_foreground) {
      effectiveInterval = _backgroundRealtimeSyncEnabled
          ? Duration(seconds: state.pollingIntervalSeconds)
          : const Duration(seconds: 300);
    } else {
      switch (state.syncMode) {
        case SyncMode.websocketHealthy:
          effectiveInterval = const Duration(seconds: 180);
          break;
        case SyncMode.websocketDegraded:
        case SyncMode.pollingFallback:
          effectiveInterval = Duration(seconds: state.pollingIntervalSeconds);
          break;
        case SyncMode.offline:
          effectiveInterval = null;
          break;
      }
    }
    if (effectiveInterval == null) return;
    _timer = Timer.periodic(effectiveInterval, (_) {
      if (!_isAuthenticated()) {
        stop();
        return;
      }
      unawaited(syncNow());
    });
  }

  void _collectIncomingMessages(
    List<CiphertextMessage> messages,
    Map<String, List<CiphertextMessage>> target,
  ) {
    final currentUserId = _currentUserId?.call();
    if (currentUserId == null || currentUserId.isEmpty) return;
    for (final message in messages) {
      if (message.senderUserId == currentUserId) continue;
      target.putIfAbsent(message.conversationId, () => []).add(message);
    }
  }

  void _notifyIncomingMessages(
    Map<String, List<CiphertextMessage>> byConversation,
    SyncSettings settings,
  ) {
    for (final entry in byConversation.entries) {
      final messages = entry.value;
      if (messages.isEmpty) continue;
      unawaited(
        _notifyNewMessages?.call(
          NewMessageNotification(
            count: messages.length,
            conversationId: entry.key,
            senderUserId:
                messages.length == 1 ? messages.first.senderUserId : null,
            messageIds:
                messages.map((message) => message.id).toList(growable: false),
            title: settings.notificationPrivacyMode ==
                    NotificationPrivacyMode.customContent
                ? settings.customNotificationTitle
                : null,
            body: settings.notificationPrivacyMode ==
                    NotificationPrivacyMode.customContent
                ? settings.customNotificationBody
                : null,
            privacyMode: settings.notificationPrivacyMode,
          ),
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _scheduleTimer();
    if (_foreground && this.state.isRunning) {
      unawaited(syncNow());
    }
  }

  void reportWebSocketHealth({
    required bool connected,
    bool receivedPong = false,
    bool reconnectFailed = false,
  }) {
    var failureStreak = state.websocketFailureStreak;
    if (reconnectFailed) {
      failureStreak += 1;
    } else if (connected || receivedPong) {
      failureStreak = 0;
    }
    final mode = !connected && failureStreak >= 3
        ? SyncMode.pollingFallback
        : connected
            ? SyncMode.websocketHealthy
            : SyncMode.websocketDegraded;
    state = state.copyWith(
      syncMode: mode,
      websocketFailureStreak: failureStreak,
      websocketReconnectCount: reconnectFailed
          ? state.websocketReconnectCount + 1
          : state.websocketReconnectCount,
      lastPongAt: receivedPong ? DateTime.now() : state.lastPongAt,
    );
    _scheduleTimer();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_observesLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
