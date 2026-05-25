import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_bottom_nav.dart';
import '../../../app/theme_mode_controller.dart';
import '../../../app/app_version.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../config/api_settings_dialog.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../keys/data/device_key_repository.dart';
import '../data/version_check_provider.dart';
import '../data/version_check_service.dart';
import '../../update/update_service.dart';

final globalPrivacyBlurEnabledProvider = FutureProvider.autoDispose<bool>((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return true;
  return ref
      .watch(conversationLocalSettingsProvider)
      .globalPrivacyBlurEnabled(userId);
});

class MyPage extends ConsumerWidget {
  const MyPage({super.key});

  Future<void> _editDisplayName(BuildContext context, WidgetRef ref) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final controller = TextEditingController(text: user.displayName);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改昵称'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '昵称'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || next.isEmpty) return;
    final updated =
        await ref.read(authRepositoryProvider).updateDisplayName(next);
    await ref
        .read(sessionControllerProvider.notifier)
        .setAuthenticated(updated);
  }

  Future<void> _editEmail(BuildContext context, WidgetRef ref) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final emailController = TextEditingController(text: user.email);
    final passwordController = TextEditingController();
    final next = await showDialog<({String email, String password})>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改邮箱'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: '新邮箱'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((
              email: emailController.text.trim(),
              password: passwordController.text,
            )),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    emailController.dispose();
    passwordController.dispose();
    if (next == null || next.email.isEmpty || next.password.isEmpty) return;
    final updated = await ref.read(authRepositoryProvider).updateEmail(
          email: next.email,
          currentPassword: next.password,
        );
    await ref
        .read(sessionControllerProvider.notifier)
        .setAuthenticated(updated);
  }

  Future<void> _editPassword(BuildContext context, WidgetRef ref) async {
    final currentController = TextEditingController();
    final nextController = TextEditingController();
    final confirmController = TextEditingController();
    final result = await showDialog<({String current, String next})>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改密码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nextController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '新密码'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: confirmController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '确认新密码'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (nextController.text != confirmController.text) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('两次输入的新密码不一致')),
                );
                return;
              }
              Navigator.of(context).pop((
                current: currentController.text,
                next: nextController.text,
              ));
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    currentController.dispose();
    nextController.dispose();
    confirmController.dispose();
    if (result == null) return;
    await ref.read(authRepositoryProvider).updatePassword(
          currentPassword: result.current,
          nextPassword: result.next,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('密码已更新')),
      );
    }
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
        );
    if (deleteLocal == null) return;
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

  Future<void> _clearCache(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清理缓存'),
            content: const Text('将清理本机聊天缓存和本机隐藏记录，不会删除服务端会话。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('清理'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await ref.read(conversationCacheRepositoryProvider).clearAll(userId);
    // Also clear downloaded update APKs and report freed space
    final updateService = UpdateService();
    final freedBytes = await updateService.clearCache();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                '缓存已清理，释放 ${(freedBytes / (1024 * 1024)).toStringAsFixed(2)} MB')),
      );
    }
  }

  void _installApk(String apkPath) {
    if (!PlatformInfo.isAndroid) return;
    try {
      UpdateService().installApk(apkPath);
    } catch (e) {
      debugPrint('Failed to invoke native installApk: $e');
    }
  }

  Future<void> _checkUpdate(BuildContext context, WidgetRef ref) async {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('正在检查更新...')),
    );

    try {
      final versionCheckService = ref.read(versionCheckServiceProvider);
      final latestInfo = await versionCheckService.checkLatestVersion();

      if (!context.mounted) return;

      if (latestInfo == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法获取版本信息')),
        );
        return;
      }

      final hasNew = VersionCheckService.hasNewVersion(
        currentVersion: appVersion,
        latestInfo: latestInfo,
      );

      if (!hasNew) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已是最新版本')),
        );
        return;
      }

      // 有新版本，显示对话框
      if (!context.mounted) return;
      final shouldDownload = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('发现新版本'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('新版本: ${latestInfo.versionName}'),
                  const SizedBox(height: 12),
                  Text('更新说明:'),
                  const SizedBox(height: 8),
                  Text(latestInfo.releaseNotes),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('下载安装'),
                ),
              ],
            ),
          ) ??
          false;

      if (shouldDownload && context.mounted) {
        // 开始下载APK
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => _DownloadProgressDialog(
            apkUrl: latestInfo.apkUrl,
            versionName: latestInfo.versionName,
            versionCheckService: ref.read(versionCheckServiceProvider),
            onDownloadComplete: (apkPath) {
              Navigator.of(context).pop();
              _installApk(apkPath);
            },
            onError: (error) {
              Navigator.of(context).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('下载失败: $error')),
                );
              }
            },
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('检查更新失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).user;
    final syncState = ref.watch(messageSyncControllerProvider);
    final apiBaseUrl = ref.watch(apiBaseUrlControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final privacyBlur = ref.watch(globalPrivacyBlurEnabledProvider);

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('我的', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: Text(user?.displayName ?? '未知用户'),
              subtitle: Text([
                if (user?.email != null) user!.email,
                if (user?.contactCode != null) '联络码：${user!.contactCode}',
              ].join('\n')),
              isThreeLine: user?.contactCode != null,
            ),
          ),
          const SizedBox(height: 12),
          _Section(
            title: '个人信息',
            children: [
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('昵称'),
                subtitle: Text(user?.displayName ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editDisplayName(context, ref),
              ),
            ],
          ),
          _Section(
            title: '安全设置',
            children: [
              ListTile(
                leading: const Icon(Icons.email_outlined),
                title: const Text('邮箱'),
                subtitle: Text(user?.email ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editEmail(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('修改密码'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editPassword(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('密钥设置'),
                subtitle: const Text('设备密钥、备份、导入和二维码'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/device-keys'),
              ),
              privacyBlur.when(
                data: (enabled) => SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('切到后台时隐藏聊天内容'),
                  subtitle: const Text('进入多任务或切换应用时显示隐藏层，保护聊天预览'),
                  value: enabled,
                  onChanged: user == null
                      ? null
                      : (value) {
                          unawaited(() async {
                            await ref
                                .read(conversationLocalSettingsProvider)
                                .setGlobalPrivacyBlurEnabled(user.id, value);
                            ref.invalidate(globalPrivacyBlurEnabledProvider);
                          }());
                        },
                ),
                loading: () => const SwitchListTile(
                  secondary: Icon(Icons.visibility_off_outlined),
                  title: Text('切到后台时隐藏聊天内容'),
                  subtitle: Text('正在读取设置…'),
                  value: true,
                  onChanged: null,
                ),
                error: (_, __) => SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('切到后台时隐藏聊天内容'),
                  subtitle: const Text('暂时无法读取设置'),
                  value: true,
                  onChanged: user == null
                      ? null
                      : (value) {
                          unawaited(() async {
                            await ref
                                .read(conversationLocalSettingsProvider)
                                .setGlobalPrivacyBlurEnabled(user.id, value);
                            ref.invalidate(globalPrivacyBlurEnabledProvider);
                          }());
                        },
                ),
              ),
            ],
          ),
          _Section(
            title: '应用设置',
            children: [
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('后端 API'),
                subtitle: Text(apiBaseUrl),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showApiBaseUrlDialog(context, ref),
              ),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('清理缓存'),
                subtitle: const Text('清理本机聊天缓存'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _clearCache(context, ref),
              ),
              _GlobalAutoDownloadTile(),
              SwitchListTile(
                secondary: const Icon(Icons.sync),
                title: const Text('消息自动同步'),
                subtitle: Text(syncState.isRunning ? '同步运行中' : '同步未运行'),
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
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('软件版本'),
                subtitle: Text(appVersion),
              ),
              ListTile(
                leading: const Icon(Icons.dark_mode_outlined),
                title: const Text('主题模式'),
                subtitle: Text(switch (themeMode) {
                  ThemeMode.dark => '深色模式',
                  ThemeMode.light => '浅色模式',
                  ThemeMode.system => '跟随系统',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final next = await showModalBottomSheet<ThemeMode>(
                    context: context,
                    showDragHandle: true,
                    builder: (context) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            title: const Text('跟随系统'),
                            onTap: () => Navigator.of(context).pop(ThemeMode.system),
                          ),
                          ListTile(
                            title: const Text('浅色模式'),
                            onTap: () => Navigator.of(context).pop(ThemeMode.light),
                          ),
                          ListTile(
                            title: const Text('深色模式'),
                            onTap: () => Navigator.of(context).pop(ThemeMode.dark),
                          ),
                        ],
                      ),
                    ),
                  );
                  if (next != null) {
                    ref.read(themeModeProvider.notifier).state = next;
                  }
                },
              ),
              if (PlatformInfo.isAndroid)
                ListTile(
                  leading: const Icon(Icons.system_update),
                  title: const Text('检查更新'),
                  subtitle: const Text('检查是否有新版本可用'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _checkUpdate(context, ref),
                ),
            ],
          ),
          const SizedBox(height: 12),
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
      bottomNavigationBar: const AppBottomNav(currentIndex: 2),
    );
  }
}

class _GlobalAutoDownloadTile extends ConsumerWidget {
  const _GlobalAutoDownloadTile();

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '不自动下载';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    return ListTile(
      leading: const Icon(Icons.download_for_offline_outlined),
      title: const Text('附件自动下载阈值（全局）'),
      subtitle: FutureBuilder<int>(
        future: userId == null
            ? Future.value(0)
            : ref
                .read(conversationLocalSettingsProvider)
                .autoDownloadBytes(userId),
        builder: (context, snapshot) {
          final value = snapshot.data ?? 0;
          return Text('当前：${_formatBytes(value)}');
        },
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: userId == null
          ? null
          : () async {
              final next = await showModalBottomSheet<int>(
                context: context,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        title: const Text('不自动下载'),
                        onTap: () => Navigator.of(context).pop(0),
                      ),
                      ListTile(
                        title: const Text('小于 1 MB'),
                        onTap: () =>
                            Navigator.of(context).pop(1024 * 1024),
                      ),
                      ListTile(
                        title: const Text('小于 10 MB'),
                        onTap: () =>
                            Navigator.of(context).pop(10 * 1024 * 1024),
                      ),
                      ListTile(
                        title: const Text('小于 50 MB'),
                        onTap: () =>
                            Navigator.of(context).pop(50 * 1024 * 1024),
                      ),
                    ],
                  ),
                ),
              );
              if (next != null) {
                await ref
                    .read(conversationLocalSettingsProvider)
                    .setAutoDownloadBytes(userId, next);
              }
            },
    );
  }
}

class _DownloadProgressDialog extends StatefulWidget {
  const _DownloadProgressDialog({
    required this.apkUrl,
    required this.versionName,
    required this.versionCheckService,
    required this.onDownloadComplete,
    required this.onError,
  });

  final String apkUrl;
  final String versionName;
  final VersionCheckService versionCheckService;
  final Function(String apkPath) onDownloadComplete;
  final Function(String error) onError;

  @override
  State<_DownloadProgressDialog> createState() =>
      _DownloadProgressDialogState();
}

class _DownloadProgressDialogState extends State<_DownloadProgressDialog> {
  late Future<void> _downloadFuture;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _downloadFuture = _startDownload();
  }

  Future<void> _startDownload() async {
    try {
      final apkPath = await widget.versionCheckService.downloadApk(
        apkUrl: widget.apkUrl,
        onProgress: (received, total) {
          final progress = ((received / total) * 100).toInt();
          if (progress != _progress && mounted) {
            setState(() {
              _progress = progress;
            });
          }
        },
      );

      if (apkPath != null && mounted) {
        widget.onDownloadComplete(apkPath);
      } else if (mounted) {
        widget.onError('下载失败');
      }
    } catch (e) {
      if (mounted) {
        widget.onError(e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('下载更新'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('正在下载 ${widget.versionName}...'),
          const SizedBox(height: 16),
          FutureBuilder<void>(
            future: _downloadFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.done) {
                if (snapshot.hasError) {
                  return const Text('下载失败');
                }
                return const Text('下载完成');
              }
              return Column(
                children: [
                  LinearProgressIndicator(value: _progress / 100),
                  const SizedBox(height: 8),
                  Text('$_progress%'),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
