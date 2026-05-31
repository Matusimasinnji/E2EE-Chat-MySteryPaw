import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum PlaintextCacheMode {
  none,
  fifteenMinutes,
  session;
}

enum NotificationPrivacyMode {
  hideAll,
  showConversation,
  showPreview,
  customContent;
}

class SyncSettings {
  const SyncSettings({
    required this.autoSyncEnabled,
    required this.pollingIntervalSeconds,
    this.plaintextCacheMode = PlaintextCacheMode.none,
    this.notificationsEnabled = true,
    this.notificationPrivacyMode = NotificationPrivacyMode.hideAll,
    this.customNotificationTitle = '匿爪',
    this.customNotificationBody = '你有新的安全消息',
    this.backgroundRealtimeSyncEnabled = false,
  });

  static const allowedPollingIntervals = [5, 10, 30, 60, 300];

  static const defaultSettings = SyncSettings(
    autoSyncEnabled: true,
    pollingIntervalSeconds: 30,
    plaintextCacheMode: PlaintextCacheMode.none,
    notificationsEnabled: true,
    notificationPrivacyMode: NotificationPrivacyMode.hideAll,
    customNotificationTitle: '匿爪',
    customNotificationBody: '你有新的安全消息',
    backgroundRealtimeSyncEnabled: false,
  );

  final bool autoSyncEnabled;
  final int pollingIntervalSeconds;
  final PlaintextCacheMode plaintextCacheMode;
  final bool notificationsEnabled;
  final NotificationPrivacyMode notificationPrivacyMode;
  final String customNotificationTitle;
  final String customNotificationBody;
  final bool backgroundRealtimeSyncEnabled;

  Duration? get interval =>
      autoSyncEnabled ? Duration(seconds: pollingIntervalSeconds) : null;

  SyncSettings copyWith({
    bool? autoSyncEnabled,
    int? pollingIntervalSeconds,
    PlaintextCacheMode? plaintextCacheMode,
    bool? notificationsEnabled,
    NotificationPrivacyMode? notificationPrivacyMode,
    String? customNotificationTitle,
    String? customNotificationBody,
    bool? backgroundRealtimeSyncEnabled,
  }) {
    return SyncSettings(
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      pollingIntervalSeconds:
          pollingIntervalSeconds ?? this.pollingIntervalSeconds,
      plaintextCacheMode: plaintextCacheMode ?? this.plaintextCacheMode,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      notificationPrivacyMode:
          notificationPrivacyMode ?? this.notificationPrivacyMode,
      customNotificationTitle:
          customNotificationTitle ?? this.customNotificationTitle,
      customNotificationBody:
          customNotificationBody ?? this.customNotificationBody,
      backgroundRealtimeSyncEnabled:
          backgroundRealtimeSyncEnabled ?? this.backgroundRealtimeSyncEnabled,
    );
  }

  Map<String, Object> toJson() => {
        'autoSyncEnabled': autoSyncEnabled,
        'pollingIntervalSeconds': pollingIntervalSeconds,
        'plaintextCacheMode': plaintextCacheMode.name,
        'notificationsEnabled': notificationsEnabled,
        'notificationPrivacyMode': notificationPrivacyMode.name,
        'customNotificationTitle': customNotificationTitle,
        'customNotificationBody': customNotificationBody,
        'backgroundRealtimeSyncEnabled': backgroundRealtimeSyncEnabled,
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
      notificationsEnabled: json['notificationsEnabled'] == null
          ? defaultSettings.notificationsEnabled
          : json['notificationsEnabled'] == true,
      notificationPrivacyMode: _parseNotificationPrivacyMode(
        json['notificationPrivacyMode']?.toString(),
      ),
      customNotificationTitle:
          json['customNotificationTitle']?.toString().trim().isNotEmpty == true
              ? json['customNotificationTitle'].toString()
              : defaultSettings.customNotificationTitle,
      customNotificationBody:
          json['customNotificationBody']?.toString().trim().isNotEmpty == true
              ? json['customNotificationBody'].toString()
              : defaultSettings.customNotificationBody,
      backgroundRealtimeSyncEnabled:
          json['backgroundRealtimeSyncEnabled'] == true,
    );
  }

  static NotificationPrivacyMode _parseNotificationPrivacyMode(String? value) {
    if (value == 'showPreview') return NotificationPrivacyMode.hideAll;
    return NotificationPrivacyMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => NotificationPrivacyMode.hideAll,
    );
  }

  static int _normalizeInterval(int value) {
    return allowedPollingIntervals.contains(value) ? value : 30;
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
