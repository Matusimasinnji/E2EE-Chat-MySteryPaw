import 'package:flutter_app/core/sync/sync_settings.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemorySyncSettingsStore implements SyncSettingsStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    this.value = value;
  }
}

void main() {
  test('SyncSettings defaults notification settings safely', () {
    final settings = SyncSettings.fromJson(const {});

    expect(settings.notificationsEnabled, isTrue);
    expect(settings.notificationPrivacyMode, NotificationPrivacyMode.hideAll);
    expect(settings.backgroundRealtimeSyncEnabled, isFalse);
  });

  test('SyncSettingsRepository persists notification settings', () async {
    final store = _MemorySyncSettingsStore();
    final repository = SyncSettingsRepository(store: store);

    const settings = SyncSettings(
      autoSyncEnabled: true,
      pollingIntervalSeconds: 10,
      notificationsEnabled: false,
      notificationPrivacyMode: NotificationPrivacyMode.showConversation,
      backgroundRealtimeSyncEnabled: true,
    );

    await repository.save(settings);
    final loaded = await repository.load();

    expect(loaded.pollingIntervalSeconds, 10);
    expect(loaded.notificationsEnabled, isFalse);
    expect(
      loaded.notificationPrivacyMode,
      NotificationPrivacyMode.showConversation,
    );
    expect(loaded.backgroundRealtimeSyncEnabled, isTrue);
  });
}
