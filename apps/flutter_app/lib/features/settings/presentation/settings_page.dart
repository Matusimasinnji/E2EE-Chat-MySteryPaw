import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_version.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../config/api_settings_dialog.dart';
import '../../../config/update_config.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../core/sync/sync_settings.dart';
import '../../../features/auth/data/auth_repository.dart';
import '../../../features/conversations/data/conversation_cache_repository.dart';
import '../../../features/keys/data/device_key_repository.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _checkForUpdates(BuildContext context, WidgetRef ref) async {
    var latestVersion = appVersion;
    var downloadUrl = UpdateConfig.apkDownloadUrl;
    var fileName = _fileNameFromUrl(downloadUrl);
    var notes = '';
    var expectedSha256 = '';
    try {
      if (UpdateConfig.manifestUrl.isNotEmpty) {
        _requireHttps(UpdateConfig.manifestUrl);
        final response =
            await ref.read(dioProvider).get<Object?>(UpdateConfig.manifestUrl);
        final data = response.data;
        if (data is Map<String, dynamic>) {
          if (!await _verifyUpdateManifest(data)) {
            throw const FormatException('Invalid update manifest signature.');
          }
          latestVersion = data['latestVersion']?.toString() ??
              data['version']?.toString() ??
              latestVersion;
          downloadUrl = data['apkUrl']?.toString() ??
              data['downloadUrl']?.toString() ??
              downloadUrl;
          fileName =
              data['fileName']?.toString() ?? _fileNameFromUrl(downloadUrl);
          notes = data['notes']?.toString() ?? '';
          expectedSha256 = data['sha256']?.toString() ?? '';
        }
      }
      _requireHttps(downloadUrl);
      if (expectedSha256.isEmpty) {
        throw const FormatException('Update manifest is missing SHA-256.');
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
    final comparisonSource =
        _versionParts(fileName).isNotEmpty ? fileName : latestVersion;
    if (_compareVersionLike(comparisonSource, appVersion) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前已经是最新版本')),
      );
      return;
    }

    final shouldDownload = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('发现新版本'),
            content: SelectableText(
              [
                '当前版本：$appVersion',
                '最新版本：$latestVersion',
                if (fileName.isNotEmpty) 'APK 文件：$fileName',
                if (notes.isNotEmpty) '更新说明：$notes',
                'APK 下载地址：$downloadUrl',
              ].join('\n'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('暂不下载'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.download),
                label: const Text('下载更新'),
              ),
            ],
          ),
        );

    if (shouldDownload == true && context.mounted) {
      await _downloadUpdateApk(
        context,
        ref,
        downloadUrl,
        fileName,
        expectedSha256,
      );
    }
  }

  Future<void> _downloadUpdateApk(
    BuildContext context,
    WidgetRef ref,
    String downloadUrl,
    String fileName,
    String expectedSha256,
  ) async {
    final apkName = fileName.trim().isEmpty ? 'nikua-update.apk' : fileName;
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('正在下载更新 APK')),
      );
      final response = await ref.read(dioProvider).get<List<int>>(
            downloadUrl,
            options: Options(responseType: ResponseType.bytes),
          );
      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const FormatException('Empty APK response.');
      }
      final actualSha256 = sha256
          .convert(data)
          .bytes
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      if (actualSha256.toLowerCase() != expectedSha256.toLowerCase()) {
        throw const FormatException('APK SHA-256 verification failed.');
      }
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '保存更新 APK',
        fileName: apkName,
        bytes: Uint8List.fromList(data),
      );
      if (!context.mounted) return;
      if (savedPath == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已取消保存更新 APK')),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('更新 APK 已保存，请从系统文件管理器安装')),
      );
    } on FormatException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Download failed.')),
      );
    }
  }

  Future<bool> _verifyUpdateManifest(Map<String, dynamic> manifest) async {
    final publicKey = UpdateConfig.manifestPublicKey;
    final signatureText = manifest['signature']?.toString();
    if (publicKey.isEmpty || signatureText == null || signatureText.isEmpty) {
      return false;
    }
    final latestVersion = manifest['latestVersion']?.toString() ??
        manifest['version']?.toString() ??
        '';
    final apkUrl = manifest['apkUrl']?.toString() ??
        manifest['downloadUrl']?.toString() ??
        '';
    final sha = manifest['sha256']?.toString() ?? '';
    final payload = manifest['signaturePayload']?.toString() ??
        '$latestVersion\n$apkUrl\n$sha';
    final encodedKey = publicKey.startsWith('ed25519:')
        ? publicKey.substring('ed25519:'.length)
        : publicKey;
    try {
      return Ed25519().verify(
        utf8.encode(payload),
        signature: Signature(
          base64Url.decode(base64Url.normalize(signatureText)),
          publicKey: SimplePublicKey(
            base64Url.decode(base64Url.normalize(encodedKey)),
            type: KeyPairType.ed25519,
          ),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  void _requireHttps(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('Update downloads require HTTPS.');
    }
  }

  String _fileNameFromUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.pathSegments.isEmpty) return '';
    return Uri.decodeComponent(parsed.pathSegments.last);
  }

  int _compareVersionLike(String latest, String current) {
    final latestParts = _versionParts(latest);
    final currentParts = _versionParts(current);
    final maxLength = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;
    for (var index = 0; index < maxLength; index++) {
      final left = index < latestParts.length ? latestParts[index] : 0;
      final right = index < currentParts.length ? currentParts[index] : 0;
      if (left != right) return left.compareTo(right);
    }
    return 0;
  }

  List<int> _versionParts(String value) {
    return RegExp(r'\d+')
        .allMatches(value)
        .map((match) => int.tryParse(match.group(0) ?? '') ?? 0)
        .toList(growable: false);
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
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
        );
    if (deleteLocal == null) {
      return;
    }
    try {
      await ref.read(authRepositoryProvider).logout();
    } finally {
      await ref.read(sessionCookieStoreProvider).clear();
      ref.read(messageSyncControllerProvider.notifier).stop();
      if (userId != null) {
        await ref.read(conversationCacheRepositoryProvider).clearAll(userId);
      }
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
    final syncSettings = ref.watch(syncSettingsRepositoryProvider);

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
        title: const Text('设置'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(user?.displayName ?? '未登录用户'),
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
                  Text('聊天体验', style: Theme.of(context).textTheme.titleMedium),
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
                    decoration: const InputDecoration(labelText: '同步频率'),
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
                  FutureBuilder<SyncSettings>(
                    future: syncSettings.load(),
                    builder: (context, snapshot) {
                      final mode = snapshot.data?.plaintextCacheMode ??
                          PlaintextCacheMode.none;
                      return DropdownButtonFormField<PlaintextCacheMode>(
                        initialValue: mode,
                        decoration: const InputDecoration(
                          labelText: '本机消息搜索',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: PlaintextCacheMode.none,
                            child: Text('不保存已解密消息'),
                          ),
                          DropdownMenuItem(
                            value: PlaintextCacheMode.fifteenMinutes,
                            child: Text('保存 15 分钟'),
                          ),
                          DropdownMenuItem(
                            value: PlaintextCacheMode.session,
                            child: Text('保存到 App 关闭'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          unawaited(ref
                              .read(messageSyncControllerProvider.notifier)
                              .setPlaintextCacheMode(value));
                        },
                      );
                    },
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
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('设备安全'),
              subtitle: const Text('管理设备密钥、备份和恢复'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/device-keys'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: const Text('API 地址'),
              subtitle: Text(apiBaseUrl),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => showApiBaseUrlDialog(context, ref),
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () => _logout(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('退出登录'),
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 18),
            ),
          ),
        ],
      ),
    );
  }
}
