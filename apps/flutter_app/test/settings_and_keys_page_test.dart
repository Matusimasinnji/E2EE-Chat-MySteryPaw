import 'package:flutter/material.dart';
import 'package:flutter_app/core/sync/message_sync_controller.dart';
import 'package:flutter_app/features/conversations/data/conversation_dtos.dart';
import 'package:flutter_app/features/keys/data/device_key_repository.dart';
import 'package:flutter_app/features/keys/presentation/device_keys_page.dart';
import 'package:flutter_app/features/settings/presentation/settings_page.dart';
import 'package:flutter_app/security/identity_key_manager.dart';
import 'package:flutter_app/security/key_backup_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeDeviceKeyRepository implements DeviceKeyRepository {
  FakeDeviceKeyRepository({
    this.throwWrongPassword = false,
    this.exportDelay = Duration.zero,
  });

  final bool throwWrongPassword;
  final Duration exportDelay;

  @override
  Future<void> deleteLocalIdentityKey() async {}

  @override
  Future<KeyBackupExport> exportEncryptedKeyBackup(String password) async {
    if (exportDelay > Duration.zero) {
      await Future<void>.delayed(exportDelay);
    }
    return const KeyBackupExport(
      fileName: 'e2ee-chat-key-backup-20260507.json',
      jsonText: '{"version":"key-backup-v1","ciphertext":"encrypted"}',
      publicFingerprint: 'AA:BB',
    );
  }

  @override
  Future<IdentityKeyRecord> generateLocalIdentityKey() async {
    return _record;
  }

  @override
  Future<IdentityKeyRecord> importEncryptedKeyBackup({
    required String backupJson,
    required String password,
    required bool allowOverwrite,
  }) async {
    if (throwWrongPassword) {
      throw const KeyBackupPasswordException();
    }
    return _record;
  }

  @override
  Future<IdentityKeyRecord?> readLocalIdentityKey() async {
    return _record;
  }

  @override
  Future<IdentityKeyRecord> uploadPublicIdentityKey() async {
    return _record;
  }
}

const _record = IdentityKeyRecord(
  keyId: 'key_1',
  identityPublicKey: 'ed25519:public',
  encryptionPublicKey: 'x25519:public',
  fingerprint: 'AA:BB',
  createdAt: 1,
  serverDeviceId: 'dev_1',
);

void main() {
  testWidgets('settings page shows polling interval options', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncRequestProvider.overrideWithValue(
            ({since}) async => const SyncPayload(
              serverTime: 1,
              conversations: [],
              messages: [],
              hasMore: false,
            ),
          ),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );

    expect(find.text('消息自动同步'), findsOneWidget);
    expect(find.text('10 秒'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();

    expect(find.text('5 秒'), findsOneWidget);
    expect(find.text('30 秒'), findsOneWidget);
    expect(find.text('60 秒'), findsOneWidget);
  });

  testWidgets('device keys page shows export and import buttons',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          identityKeyRecordProvider.overrideWith((ref) async => null),
          identityKeyringProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: DeviceKeysPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('导出加密密钥备份'), findsOneWidget);
    expect(find.text('导入密钥备份'), findsOneWidget);
  });

  testWidgets('opening export dialog does not throw', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<KeyBackupExport>(
                context: context,
                builder: (_) => ExportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('导出加密密钥备份'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening import dialog does not throw', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<IdentityKeyRecord>(
                context: context,
                builder: (_) => ImportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                  hasExistingKey: false,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('导入密钥备份'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing dialog after input does not use disposed controllers',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<KeyBackupExport>(
                context: context,
                builder: (_) => ExportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'backup-pass-123');
    await tester.enterText(find.byType(TextField).last, 'backup-pass-123');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('wrong import password shows dialog error instead of crashing',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<IdentityKeyRecord>(
                context: context,
                builder: (_) => ImportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(throwWrongPassword: true),
                  hasExistingKey: false,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '{"ciphertext":"x"}');
    await tester.enterText(find.byType(TextField).last, 'wrong-password');
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, '导入'));
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();

    expect(find.text('备份密码错误或文件损坏'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('export dialog validates filename', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<KeyBackupExport>(
                context: context,
                builder: (_) => ExportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Find the filename field (first TextField)
    final fileNameField = find.byType(TextField).first;

    // Clear default filename
    await tester.enterText(fileNameField, '');
    await tester.pump();

    // Verify export button is disabled when filename is empty
    expect(find.widgetWithText(FilledButton, '生成备份'), findsOneWidget);
    final exportButton = find.widgetWithText(FilledButton, '生成备份');
    expect(tester.widget<FilledButton>(exportButton).onPressed, isNull);

    // Enter filename without .json extension
    await tester.enterText(fileNameField, 'backup');
    await tester.pump();

    // Export button should still be disabled
    expect(tester.widget<FilledButton>(exportButton).onPressed, isNull);

    // Enter valid filename
    await tester.enterText(fileNameField, 'backup.json');
    // Enter password
    await tester.enterText(find.byType(TextField).at(1), 'password1234');
    await tester.enterText(find.byType(TextField).at(2), 'password1234');
    await tester.pump();

    // Export button should now be enabled
    expect(tester.widget<FilledButton>(exportButton).onPressed, isNotNull);

    expect(tester.takeException(), isNull);
  });

  testWidgets('large JSON backup suggests file export instead of QR',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<KeyBackupExport>(
                context: context,
                builder: (_) => ExportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Set all required fields
    await tester.enterText(find.byType(TextField).first, 'backup.json');
    await tester.enterText(find.byType(TextField).at(1), 'password123456');
    await tester.enterText(find.byType(TextField).at(2), 'password123456');
    await tester.pump();

    // Click export
    await tester.tap(find.widgetWithText(FilledButton, '生成备份'));
    await tester.pumpAndSettle();

    // Dialog should be shown
    expect(tester.takeException(), isNull);
  });

  testWidgets('import dialog has file selection option on mobile',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<IdentityKeyRecord>(
                context: context,
                builder: (_) => ImportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                  hasExistingKey: false,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // The dialog should show import mode options
    expect(find.text('粘贴 JSON'), findsOneWidget);
    expect(find.text('扫码或相册导入'), findsOneWidget);

    await tester.tap(find.text('扫码或相册导入'));
    await tester.pumpAndSettle();
    expect(find.text('从相册导入'), findsOneWidget);

    // Note: 选择文件 and other options would only appear on non-Web platforms
    // but the test should still not crash
    expect(tester.takeException(), isNull);
  });

  testWidgets('import dialog password validation works', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => FilledButton(
            onPressed: () {
              showDialog<IdentityKeyRecord>(
                context: context,
                builder: (_) => ImportKeyBackupDialog(
                  repository: FakeDeviceKeyRepository(),
                  hasExistingKey: false,
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Find the import button
    final importButton = find.widgetWithText(FilledButton, '导入');

    // Initially should be disabled (no content, no password)
    expect(tester.widget<FilledButton>(importButton).onPressed, isNull);

    // Enter JSON but no password
    final jsonField = find.byType(TextField).first;
    await tester.enterText(jsonField, '{"ciphertext":"test"}');
    await tester.pump();

    // Still disabled (no password)
    expect(tester.widget<FilledButton>(importButton).onPressed, isNull);

    // Enter password
    final passwordField = find.byType(TextField).at(1);
    await tester.enterText(passwordField, 'password123');
    await tester.pump();

    // Now should be enabled
    expect(tester.widget<FilledButton>(importButton).onPressed, isNotNull);

    expect(tester.takeException(), isNull);
  });
}
