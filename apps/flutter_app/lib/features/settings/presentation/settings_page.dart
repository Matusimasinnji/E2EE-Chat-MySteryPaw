import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_version.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../config/api_settings_dialog.dart';
import '../../../config/update_config.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../features/auth/data/auth_repository.dart';
import '../../../features/keys/data/device_key_repository.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _checkForUpdates(BuildContext context, WidgetRef ref) async {
    var latestVersion = appVersion;
    var downloadUrl = UpdateConfig.apkDownloadUrl;
    var notes = '';
    try {
      if (UpdateConfig.manifestUrl.isNotEmpty) {
        final response =
            await ref.read(dioProvider).get<Object?>(UpdateConfig.manifestUrl);
        final data = response.data;
        if (data is Map<String, dynamic>) {
          latestVersion = data['latestVersion']?.toString() ??
              data['version']?.toString() ??
              latestVersion;
          downloadUrl = data['apkUrl']?.toString() ??
              data['downloadUrl']?.toString() ??
              downloadUrl;
          notes = data['notes']?.toString() ?? '';
        }
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('检查更新失败，请稍后重试')),
        );
      }
      return;
    }

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('检查更新'),
        content: SelectableText(
          [
            '当前版本：$appVersion',
            '最新版本：$latestVersion',
            if (notes.isNotEmpty) '更新说明：$notes',
            'APK 下载地址：$downloadUrl',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: downloadUrl));
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: const Icon(Icons.copy),
            label: const Text('复制地址'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final deleteLocal = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('退出登录'),
            content: const Text('是否同时删除本地缓存记录和本地设备密钥？不删除时，本地密钥会保留在此设备。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('仅退出'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除并退出'),
              ),
            ],
          ),
        ) ??
        false;
    try {
      await ref.read(authRepositoryProvider).logout();
    } finally {
      await ref.read(sessionCookieStoreProvider).clear();
      ref.read(messageSyncControllerProvider.notifier).stop();
      if (deleteLocal) {
        try {
          await ref.read(deviceKeyRepositoryProvider).deleteLocalIdentityKey();
        } catch (_) {}
      }
      await ref.read(sessionControllerProvider.notifier).clear();
    }
    if (context.mounted) {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionControllerProvider);
    final syncState = ref.watch(messageSyncControllerProvider);
    final apiBaseUrl = ref.watch(apiBaseUrlControllerProvider);
    final user = session.user;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/chats');
            }
          },
        ),
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              title: const Text('API baseUrl'),
              subtitle: Text(apiBaseUrl),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => showApiBaseUrlDialog(context, ref),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: Text(user?.displayName ?? 'Unknown user'),
              subtitle: Text(user?.email ?? ''),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('软件版本'),
              subtitle: const Text(appVersion),
              trailing: IconButton(
                tooltip: '检查更新',
                onPressed: () => _checkForUpdates(context, ref),
                icon: const Icon(Icons.system_update_alt),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('消息自动同步',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用自动同步'),
                    subtitle: const Text('前台定时同步，回到前台会立即同步一次'),
                    value: syncState.autoSyncEnabled,
                    onChanged: (enabled) {
                      unawaited(
                        ref
                            .read(messageSyncControllerProvider.notifier)
                            .setInterval(
                              enabled
                                  ? Duration(
                                      seconds: syncState.pollingIntervalSeconds,
                                    )
                                  : null,
                            ),
                      );
                    },
                  ),
                  DropdownButtonFormField<int>(
                    key: ValueKey(syncState.pollingIntervalSeconds),
                    initialValue: syncState.pollingIntervalSeconds,
                    decoration: const InputDecoration(labelText: '轮询频率'),
                    items: const [
                      DropdownMenuItem(value: 5, child: Text('5 秒')),
                      DropdownMenuItem(value: 10, child: Text('10 秒')),
                      DropdownMenuItem(value: 30, child: Text('30 秒')),
                      DropdownMenuItem(value: 60, child: Text('60 秒')),
                    ],
                    onChanged: syncState.autoSyncEnabled
                        ? (value) {
                            if (value == null) {
                              return;
                            }
                            unawaited(
                              ref
                                  .read(messageSyncControllerProvider.notifier)
                                  .setInterval(Duration(seconds: value)),
                            );
                          }
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: syncState.isSyncing
                            ? null
                            : () => ref
                                .read(messageSyncControllerProvider.notifier)
                                .syncNow(),
                        icon: syncState.isSyncing
                            ? const SizedBox.square(
                                dimension: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync),
                        label: const Text('立即同步一次'),
                      ),
                      Text(syncState.isRunning ? '同步运行中' : '同步未运行'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '最近同步时间：${syncState.lastSyncedAt?.toLocal().toString() ?? '尚未同步'}',
                  ),
                  const SizedBox(height: 4),
                  Text('最近同步结果：${syncState.lastResult}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => _logout(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('退出登录'),
          ),
        ],
      ),
    );
  }
}
