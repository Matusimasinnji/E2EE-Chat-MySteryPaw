enum SyncMode {
  websocketHealthy,
  websocketDegraded,
  pollingFallback,
  offline,
}

class SyncState {
  const SyncState({
    required this.autoSyncEnabled,
    required this.pollingIntervalSeconds,
    required this.isRunning,
    required this.isSyncing,
    required this.syncMode,
    this.websocketReconnectCount = 0,
    this.websocketFailureStreak = 0,
    this.lastPongAt,
    this.lastSyncedAt,
    this.lastServerTime,
    this.lastResult = '尚未同步',
  });

  const SyncState.initial()
      : autoSyncEnabled = true,
        pollingIntervalSeconds = 10,
        isRunning = false,
        isSyncing = false,
        syncMode = SyncMode.websocketDegraded,
        websocketReconnectCount = 0,
        websocketFailureStreak = 0,
        lastPongAt = null,
        lastSyncedAt = null,
        lastServerTime = null,
        lastResult = '尚未同步';

  final bool autoSyncEnabled;
  final int pollingIntervalSeconds;
  final bool isRunning;
  final bool isSyncing;
  final SyncMode syncMode;
  final int websocketReconnectCount;
  final int websocketFailureStreak;
  final DateTime? lastPongAt;
  final DateTime? lastSyncedAt;
  final int? lastServerTime;
  final String lastResult;

  Duration? get interval =>
      autoSyncEnabled ? Duration(seconds: pollingIntervalSeconds) : null;

  SyncState copyWith({
    bool? autoSyncEnabled,
    int? pollingIntervalSeconds,
    bool? isRunning,
    bool? isSyncing,
    SyncMode? syncMode,
    int? websocketReconnectCount,
    int? websocketFailureStreak,
    DateTime? lastPongAt,
    bool clearLastPongAt = false,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    int? lastServerTime,
    bool clearLastServerTime = false,
    String? lastResult,
  }) {
    return SyncState(
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      pollingIntervalSeconds:
          pollingIntervalSeconds ?? this.pollingIntervalSeconds,
      isRunning: isRunning ?? this.isRunning,
      isSyncing: isSyncing ?? this.isSyncing,
      syncMode: syncMode ?? this.syncMode,
      websocketReconnectCount:
          websocketReconnectCount ?? this.websocketReconnectCount,
      websocketFailureStreak:
          websocketFailureStreak ?? this.websocketFailureStreak,
      lastPongAt: clearLastPongAt ? null : lastPongAt ?? this.lastPongAt,
      lastSyncedAt:
          clearLastSyncedAt ? null : lastSyncedAt ?? this.lastSyncedAt,
      lastServerTime:
          clearLastServerTime ? null : lastServerTime ?? this.lastServerTime,
      lastResult: lastResult ?? this.lastResult,
    );
  }
}
