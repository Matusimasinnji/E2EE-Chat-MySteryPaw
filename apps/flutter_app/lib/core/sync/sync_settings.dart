import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum PlaintextCacheMode {
  none,
  fifteenMinutes,
  session;
}

class SyncSettings {
  const SyncSettings({
    required this.autoSyncEnabled,
    required this.pollingIntervalSeconds,
    this.plaintextCacheMode = PlaintextCacheMode.none,
  });

  static const defaultSettings = SyncSettings(
    autoSyncEnabled: true,
    pollingIntervalSeconds: 30,
    plaintextCacheMode: PlaintextCacheMode.none,
  );

  final bool autoSyncEnabled;
  final int pollingIntervalSeconds;
  final PlaintextCacheMode plaintextCacheMode;

  Duration? get interval =>
      autoSyncEnabled ? Duration(seconds: pollingIntervalSeconds) : null;

  SyncSettings copyWith({
    bool? autoSyncEnabled,
    int? pollingIntervalSeconds,
    PlaintextCacheMode? plaintextCacheMode,
  }) {
    return SyncSettings(
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      pollingIntervalSeconds:
          pollingIntervalSeconds ?? this.pollingIntervalSeconds,
      plaintextCacheMode: plaintextCacheMode ?? this.plaintextCacheMode,
    );
  }

  Map<String, Object> toJson() => {
        'autoSyncEnabled': autoSyncEnabled,
        'pollingIntervalSeconds': pollingIntervalSeconds,
        'plaintextCacheMode': plaintextCacheMode.name,
      };

  factory SyncSettings.fromJson(Map<String, dynamic> json) {
    final interval = int.tryParse(
          json['pollingIntervalSeconds']?.toString() ?? '',
        ) ??
        defaultSettings.pollingIntervalSeconds;

    return SyncSettings(
      autoSyncEnabled: json['autoSyncEnabled'] == null
          ? true
          : json['autoSyncEnabled'] == true,
      pollingIntervalSeconds: _normalizeInterval(interval),
      plaintextCacheMode: PlaintextCacheMode.values.firstWhere(
        (mode) => mode.name == json['plaintextCacheMode']?.toString(),
        orElse: () => PlaintextCacheMode.none,
      ),
    );
  }

  static int _normalizeInterval(int value) {
    return const [30, 60].contains(value) ? value : 30;
  }
}

abstract class SyncSettingsStore {
  Future<String?> read();

  Future<void> write(String value);
}

class SecureSyncSettingsStore implements SyncSettingsStore {
  SecureSyncSettingsStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _settingsKey = 'e2ee.sync.settings';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() {
    return _storage.read(key: _settingsKey);
  }

  @override
  Future<void> write(String value) {
    return _storage.write(key: _settingsKey, value: value);
  }
}

class SyncSettingsRepository {
  const SyncSettingsRepository({required SyncSettingsStore store})
      : _store = store;

  final SyncSettingsStore _store;

  Future<SyncSettings> load() async {
    final raw = await _store.read();
    if (raw == null || raw.isEmpty) {
      return SyncSettings.defaultSettings;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return SyncSettings.fromJson(decoded);
      }
    } catch (_) {
      // Corrupt local settings should not prevent the app from syncing.
    }
    return SyncSettings.defaultSettings;
  }

  Future<void> save(SyncSettings settings) {
    return _store.write(jsonEncode(settings.toJson()));
  }
}
