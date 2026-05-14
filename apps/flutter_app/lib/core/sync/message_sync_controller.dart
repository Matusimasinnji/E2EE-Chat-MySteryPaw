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
    notifyNewMessages: (count) =>
        ref.read(localNotificationServiceProvider).showNewMessages(count),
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
    Future<void> Function(int count)? notifyNewMessages,
    bool observeLifecycle = true,
  })  : _syncRequest = syncRequest,
        _loadSettings = loadSettings,
        _saveSettings = saveSettings,
        _isAuthenticated = isAuthenticated,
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
  final Future<void> Function(int count)? _notifyNewMessages;
  final bool _observesLifecycle;

  Timer? _timer;
  Future<void>? _inFlight;
  bool _foreground = true;
  bool _disposed = false;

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
    state = state.copyWith(
      autoSyncEnabled: settings.autoSyncEnabled,
      pollingIntervalSeconds: settings.pollingIntervalSeconds,
      isRunning: settings.autoSyncEnabled,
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
    final settings = SyncSettings(
      autoSyncEnabled: interval != null,
      pollingIntervalSeconds:
          interval?.inSeconds ?? state.pollingIntervalSeconds,
    );
    await _saveSettings(settings);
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

  Future<void> syncNow() {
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
      final payload = await _syncRequest(since: state.lastServerTime);
      if (!_isAuthenticated() || _disposed) {
        return;
      }
      if (!_foreground && payload.messages.isNotEmpty) {
        unawaited(_notifyNewMessages?.call(payload.messages.length));
      }
      state = state.copyWith(
        isSyncing: false,
        lastSyncedAt: DateTime.now(),
        lastServerTime: payload.serverTime,
        lastResult:
            '同步完成：${payload.conversations.length} 个会话，${payload.messages.length} 条消息',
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
    final interval = state.interval;
    if (!state.isRunning || interval == null) {
      return;
    }

    final effectiveInterval =
        _foreground ? interval : const Duration(seconds: 3);
    _timer = Timer.periodic(effectiveInterval, (_) {
      if (!_isAuthenticated()) {
        stop();
        return;
      }
      unawaited(syncNow());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _scheduleTimer();
    if (_foreground && this.state.isRunning) {
      unawaited(syncNow());
    }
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
