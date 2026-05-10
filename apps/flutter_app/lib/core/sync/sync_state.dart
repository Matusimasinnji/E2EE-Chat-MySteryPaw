class SyncState {
  const SyncState({
    required this.autoSyncEnabled,
    required this.pollingIntervalSeconds,
    required this.isRunning,
    required this.isSyncing,
    this.lastSyncedAt,
    this.lastServerTime,
    this.lastResult = '尚未同步',
  });

  const SyncState.initial()
      : autoSyncEnabled = true,
        pollingIntervalSeconds = 10,
        isRunning = false,
        isSyncing = false,
        lastSyncedAt = null,
        lastServerTime = null,
        lastResult = '尚未同步';

  final bool autoSyncEnabled;
  final int pollingIntervalSeconds;
  final bool isRunning;
  final bool isSyncing;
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
      lastSyncedAt:
          clearLastSyncedAt ? null : lastSyncedAt ?? this.lastSyncedAt,
      lastServerTime:
          clearLastServerTime ? null : lastServerTime ?? this.lastServerTime,
      lastResult: lastResult ?? this.lastResult,
    );
  }
}
