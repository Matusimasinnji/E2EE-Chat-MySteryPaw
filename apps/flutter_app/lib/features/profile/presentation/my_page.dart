import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../../../app/app_version.dart';
import '../../../app/theme_mode_controller.dart';
import '../../../config/api_base_url_controller.dart';
import '../../../config/api_settings_dialog.dart';
import '../../../core/auth/session_controller.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/security/privacy_protection_controller.dart';
import '../../../core/security/screen_security_provider.dart';
import '../../../core/sync/message_sync_controller.dart';
import '../../../i18n/app_language_controller.dart';
import '../../../i18n/app_strings.dart';
import '../../../i18n/language_settings_dialog.dart';
import '../../auth/data/auth_repository.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import '../../conversations/data/conversation_local_settings.dart';
import '../../keys/data/device_key_repository.dart';
import '../../keys/presentation/key_backup_helpers.dart';
import '../../mailbox/data/mailbox_package.dart';
import '../../settings/presentation/widgets/settings_group.dart';
import '../../update/update_service.dart';
import '../data/version_check_provider.dart';
import '../data/version_check_service.dart';
import 'profile_navigation_state.dart';

const List<int> _autoDownloadSizeOptions = <int>[
  0,
  1 * 1024 * 1024,
  5 * 1024 * 1024,
  10 * 1024 * 1024,
  20 * 1024 * 1024,
  50 * 1024 * 1024,
];

String _formatLimitLabel(int bytes) {
  if (bytes <= 0) return '不启用自动下载';
  if (bytes >= 1024 * 1024) {
    return '小于 ${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  }
  return '小于 ${(bytes / 1024).toStringAsFixed(0)} KB';
}

String _formatAutoDownloadLabel(int bytes) {
  if (bytes <= 0) return '不启用自动下载';
  return '${_formatLimitLabel(bytes)} 时自动下载';
}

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
          textInputAction: TextInputAction.done,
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

  Future<void> _copyContactCode(BuildContext context, WidgetRef ref) async {
    final contactCode = ref.read(sessionControllerProvider).user?.contactCode;
    if (contactCode == null || contactCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前账号还没有联络码')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: contactCode));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('联络码已复制')),
      );
    }
  }

  Future<void> _chooseThemeMode(BuildContext context, WidgetRef ref) async {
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
  }

  Future<int?> _chooseAutoDownload(
    BuildContext context,
    int currentBytes,
  ) async {
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              leading: Icon(Icons.downloading_outlined),
              title: Text('选择自动下载大小范围'),
              subtitle: Text('超过设定大小的附件将不会自动下载。'),
            ),
            for (final option in _autoDownloadSizeOptions)
              ListTile(
                leading: Icon(
                  option == currentBytes
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(_formatAutoDownloadLabel(option)),
                subtitle: option == 0
                    ? const Text('手动点开时再下载')
                    : Text('阈值：${_formatLimitLabel(option)}'),
                onTap: () => Navigator.of(context).pop(option),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _clearCache(BuildContext context, WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;

    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('清理缓存'),
            content: const Text('将清理本机聊天缓存与下载缓存，不会删除服务端记录。'),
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
    final freedBytes = await UpdateService().clearCache();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '缓存已清理，释放 ${(freedBytes / (1024 * 1024)).toStringAsFixed(2)} MB',
          ),
        ),
      );
    }
  }

  void _installApk(String apkPath) {
    if (!PlatformInfo.isAndroid) return;
    try {
      UpdateService().installApk(apkPath);
    } catch (error) {
      debugPrint('Failed to invoke native installApk: $error');
    }
  }

  Future<void> _checkUpdate(BuildContext context, WidgetRef ref) async {
    if (!PlatformInfo.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前平台暂不支持应用内更新')),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('正在检查更新')),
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
          const SnackBar(content: Text('已经是最新版本')),
        );
        return;
      }

      final shouldDownload = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('发现新版本'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('版本号：${latestInfo.versionName}'),
                  const SizedBox(height: 12),
                  const Text('更新说明'),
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

      if (!shouldDownload || !context.mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _DownloadProgressDialog(
          apkUrl: latestInfo.apkUrl,
          versionCheckService: ref.read(versionCheckServiceProvider),
          onDownloadComplete: (apkPath) {
            Navigator.of(context).pop();
            _installApk(apkPath);
          },
          onError: (error) {
            Navigator.of(context).pop();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('下载失败：$error')),
              );
            }
          },
        ),
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('检查更新失败：$error')),
        );
      }
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final deleteLocal = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('是否同时删除本地聊天缓存和设备密钥？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('仅退出登录'),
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

  String _themeModeText(AppStrings strings, ThemeMode mode) {
    return strings.themeModeLabel(mode);
  }

  String _formatAutoDownload(int bytes) {
    return _formatAutoDownloadLabel(bytes);
  }

  Future<void> _openSection(
    BuildContext context,
    WidgetRef ref,
    Widget page,
  ) async {
    final depth = ref.read(profileSubPageDepthProvider);
    ref.read(profileSubPageDepthProvider.notifier).state = depth + 1;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => page),
      );
    } finally {
      final nextDepth = ref.read(profileSubPageDepthProvider) - 1;
      ref.read(profileSubPageDepthProvider.notifier).state =
          nextDepth < 0 ? 0 : nextDepth;
    }
  }

  Future<void> _decryptMailPackage(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    String title = '加密包解密结果';
    String body;
    try {
      final parsed = await ref.read(mailboxPackageServiceProvider).parse(bytes);
      body = [
        '状态：解密成功',
        '包 ID：${parsed.packageId}',
        '发送方：${parsed.sender}',
        '类型：${parsed.fileType}',
        '序号：${parsed.sequence}',
        '生成时间：${parsed.generatedAt.toLocal()}',
        '',
        parsed.message,
      ].join('\n');
    } catch (error) {
      title = '加密包解密失败';
      body = '未成功解密\n\n$error';
    }
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _SectionScaffold(
          title: title,
          child: SelectableText(body),
        ),
      ),
    );
  }

  Future<void> _createMailPackage(BuildContext context, WidgetRef ref) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const _CreateMailPackagePage()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).user;
    final strings = ref.watch(appStringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : const Color(0xFFF2F2F7);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        centerTitle: false,
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          strings.myPageTitle,
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _ProfileOverviewCard(
            displayName: user?.displayName ?? strings.loginGuestDisplayName,
            email: user?.email ?? strings.loginGuestEmail,
            contactCode: user?.contactCode,
            isGuest: user?.isGuest ?? true,
            onTap: () => _openSection(
              context,
              ref,
              _SectionScaffold(
                title: strings.accountTitle,
                child: _AccountSection(
                  onEditDisplayName: () => _editDisplayName(context, ref),
                  onEditEmail: () => _editEmail(context, ref),
                  onEditPassword: () => _editPassword(context, ref),
                  onCopyContactCode: () => _copyContactCode(context, ref),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            title: '',
            children: [
              SettingsRow(
                title: strings.accountTitle,
                subtitle: strings.accountSubtitle,
                leading: const Icon(Icons.person_outline),
                onTap: () => _openSection(
                  context,
                  ref,
                  _SectionScaffold(
                    title: strings.accountTitle,
                    child: _AccountSection(
                      onEditDisplayName: () => _editDisplayName(context, ref),
                      onEditEmail: () => _editEmail(context, ref),
                      onEditPassword: () => _editPassword(context, ref),
                      onCopyContactCode: () => _copyContactCode(context, ref),
                    ),
                  ),
                ),
              ),
              SettingsRow(
                title: strings.securityTitle,
                subtitle: strings.securitySubtitle,
                leading: const Icon(Icons.shield_outlined),
                onTap: () => _openSection(
                  context,
                  ref,
                  _SectionScaffold(
                    title: strings.securityTitle,
                    child: _SecuritySection(
                      autoDownloadText: _formatAutoDownload,
                      onChooseAutoDownload: (context, currentBytes) =>
                          _chooseAutoDownload(context, currentBytes),
                    ),
                  ),
                ),
              ),
              SettingsRow(
                title: strings.appSectionTitle,
                subtitle: strings.appSectionSubtitle,
                leading: const Icon(Icons.app_settings_alt_outlined),
                onTap: () => _openSection(
                  context,
                  ref,
                  _SectionScaffold(
                    title: strings.appSectionTitle,
                    child: _AppSection(
                      themeModeText: (mode) => _themeModeText(strings, mode),
                      strings: strings,
                      onChooseThemeMode: () => _chooseThemeMode(context, ref),
                      onOpenApiSettings: () =>
                          showApiBaseUrlDialog(context, ref),
                      onCreateMailPackage: () =>
                          _createMailPackage(context, ref),
                      onDecryptMailPackage: () =>
                          _decryptMailPackage(context, ref),
                    ),
                  ),
                ),
              ),
              SettingsRow(
                title: strings.storageTitle,
                subtitle: strings.storageSubtitle,
                leading: const Icon(Icons.storage_outlined),
                onTap: () => _openSection(
                  context,
                  ref,
                  _SectionScaffold(
                    title: strings.storageTitle,
                    child: _StorageSection(
                      onOpenStorageDetails: () => _openSection(
                        context,
                        ref,
                        const _StorageDetailsPageV2(),
                      ),
                      onClearCache: () => _clearCache(context, ref),
                    ),
                  ),
                ),
              ),
              SettingsRow(
                title: strings.aboutTitle,
                subtitle: strings.aboutSubtitle,
                leading: const Icon(Icons.info_outline),
                onTap: () => _openSection(
                  context,
                  ref,
                  _SectionScaffold(
                    title: strings.aboutTitle,
                    child: _AboutSection(
                      onCheckUpdate: () => _checkUpdate(context, ref),
                      onOpenRelatedDocuments: () => _openSection(
                        context,
                        ref,
                        const _HtmlAssetPlaceholderPage(
                          title: '相关文档',
                          assetPath: 'assets/about/related_documents.html',
                        ),
                      ),
                      onOpenRewardDeveloper: () => _openSection(
                        context,
                        ref,
                        const _HtmlAssetPlaceholderPage(
                          title: '打赏开发者',
                          assetPath: 'assets/about/reward_developer.html',
                        ),
                      ),
                      onOpenDeveloperInfo: () => _openSection(
                        context,
                        ref,
                        const _DeveloperInfoPage(),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: '',
            children: [
              SettingsRow(
                title: '退出登录',
                leading: const Icon(Icons.logout),
                onTap: () => _logout(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileOverviewCard extends StatelessWidget {
  const _ProfileOverviewCard({
    required this.displayName,
    required this.email,
    required this.contactCode,
    required this.isGuest,
    required this.onTap,
  });

  final String displayName;
  final String email;
  final String? contactCode;
  final bool isGuest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = displayName.trim().isEmpty
        ? '?'
        : displayName.trim().substring(0, 1).toUpperCase();

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Ink(
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF1C1C1E)
              : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 30,
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isGuest)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '临时身份',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '联络码：${contactCode?.trim().isNotEmpty == true ? contactCode!.trim() : '暂未生成'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionScaffold extends StatelessWidget {
  const _SectionScaffold({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [child],
      ),
    );
  }
}

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.onEditDisplayName,
    required this.onEditEmail,
    required this.onEditPassword,
    required this.onCopyContactCode,
  });

  final VoidCallback onEditDisplayName;
  final VoidCallback onEditEmail;
  final VoidCallback onEditPassword;
  final VoidCallback onCopyContactCode;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: '昵称',
          subtitle: '修改展示名称',
          leading: const Icon(Icons.badge_outlined),
          onTap: onEditDisplayName,
        ),
        SettingsRow(
          title: '邮箱',
          subtitle: '修改登录邮箱',
          leading: const Icon(Icons.mail_outline),
          onTap: onEditEmail,
        ),
        SettingsRow(
          title: '修改密码',
          subtitle: '更新当前账号密码',
          leading: const Icon(Icons.lock_outline),
          onTap: onEditPassword,
        ),
        SettingsRow(
          title: '复制联络码',
          subtitle: '复制当前账号联络码',
          leading: const Icon(Icons.qr_code_2_outlined),
          onTap: onCopyContactCode,
        ),
      ],
    );
  }
}

class _SecuritySection extends ConsumerStatefulWidget {
  const _SecuritySection({
    required this.autoDownloadText,
    required this.onChooseAutoDownload,
  });

  final String Function(int bytes) autoDownloadText;
  final Future<int?> Function(BuildContext context, int currentBytes)
      onChooseAutoDownload;

  @override
  ConsumerState<_SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends ConsumerState<_SecuritySection> {
  bool? _syncCapturedMediaToGalleryOverride;
  bool? _globalPrivacyBlurOverride;
  int? _autoDownloadBytesOverride;

  Future<void> _persistSyncCapturedMediaToGallery(
    String userId,
    bool value,
  ) async {
    setState(() => _syncCapturedMediaToGalleryOverride = value);
    try {
      await ref
          .read(conversationLocalSettingsProvider)
          .setSyncCapturedMediaToGallery(userId, value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _syncCapturedMediaToGalleryOverride = !value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新相册同步设置失败：$error')),
      );
    }
  }

  Future<void> _persistGlobalPrivacyBlur(
    String userId,
    bool value,
  ) async {
    setState(() => _globalPrivacyBlurOverride = value);
    try {
      await ref
          .read(conversationLocalSettingsProvider)
          .setGlobalPrivacyBlurEnabled(userId, value);
      await ref.read(screenProtectionEnabledProvider.notifier).toggle(value);
      if (!mounted) return;
      ref
          .read(privacyProtectionControllerProvider.notifier)
          .setGlobalPrivacyBlurEnabled(value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _globalPrivacyBlurOverride = !value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新后台保护失败：$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(sessionControllerProvider).user?.id;
    return FutureBuilder<bool>(
      future: userId == null
          ? Future.value(true)
          : ref
              .watch(conversationLocalSettingsProvider)
              .globalPrivacyBlurEnabled(userId),
      builder: (context, blurSnapshot) {
        final globalBlurEnabled =
            _globalPrivacyBlurOverride ?? (blurSnapshot.data ?? true);
        return Column(
          children: [
            SettingsGroup(
              title: '账户与密钥',
              children: [
                SettingsRow(
                  title: '应用锁',
                  subtitle: 'PIN、图案、混合密码与生物识别解锁',
                  leading: const Icon(Icons.lock_outline),
                  onTap: () => context.push('/app-lock'),
                ),
                SettingsRow(
                  title: '设备密钥',
                  subtitle: '查看当前设备密钥与指纹',
                  leading: const Icon(Icons.vpn_key_outlined),
                  onTap: () => context.push('/device-keys'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SettingsGroup(
              title: '隐私与本机行为',
              children: [
                SettingsRow(
                  title: '聊天链接打开',
                  subtitle: '打开方式、打开前确认与强制 HTTPS',
                  leading: const Icon(Icons.link_outlined),
                  onTap: userId == null
                      ? null
                      : () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  _ChatLinkSettingsPage(userId: userId),
                            ),
                          ),
                ),
                FutureBuilder<int>(
                  future: userId == null
                      ? Future.value(0)
                      : ref
                          .watch(conversationLocalSettingsProvider)
                          .autoDownloadBytes(userId),
                  builder: (context, downloadSnapshot) {
                    final autoDownloadBytes =
                        _autoDownloadBytesOverride ?? (downloadSnapshot.data ?? 0);
                    return SettingsRow(
                      title: '附件自动下载',
                      subtitle: widget.autoDownloadText(autoDownloadBytes),
                      leading: const Icon(Icons.download_for_offline_outlined),
                      onTap: userId == null
                          ? null
                          : () async {
                              final next = await widget.onChooseAutoDownload(
                                context,
                                autoDownloadBytes,
                              );
                              if (next == null) return;
                              setState(() => _autoDownloadBytesOverride = next);
                              await ref
                                  .read(conversationLocalSettingsProvider)
                                  .setAutoDownloadBytes(userId, next);
                            },
                    );
                  },
                ),
                FutureBuilder<bool>(
                  future: userId == null
                      ? Future.value(false)
                      : ref
                          .watch(conversationLocalSettingsProvider)
                          .syncCapturedMediaToGallery(userId),
                  builder: (context, syncSnapshot) {
                    final syncToGallery =
                        _syncCapturedMediaToGalleryOverride ??
                            (syncSnapshot.data ?? false);
                    return SwitchListTile(
                      secondary: const Icon(Icons.photo_library_outlined),
                      title: const Text('拍摄后同步到相册'),
                      subtitle: const Text('仅对 App 内拍摄照片/视频生效'),
                      value: syncToGallery,
                      onChanged: userId == null
                          ? null
                          : (value) => unawaited(
                                _persistSyncCapturedMediaToGallery(
                                  userId,
                                  value,
                                ),
                              ),
                    );
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off),
                  title: const Text('后台保护（全局）'),
                  subtitle: const Text('应用切到后台时自动模糊内容'),
                  value: globalBlurEnabled,
                  onChanged: userId == null
                      ? null
                      : (value) => unawaited(
                            _persistGlobalPrivacyBlur(userId, value),
                          ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ChatLinkSettingsPage extends ConsumerWidget {
  const _ChatLinkSettingsPage({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsValue = ref.watch(chatLinkSettingsProvider(userId));
    return _SectionScaffold(
      title: '聊天链接打开',
      child: settingsValue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (settings) => Column(
          children: [
            SettingsGroup(
              title: '',
              children: [
                SettingsRow(
                  title: '打开方式',
                  subtitle: settings.openMode.label,
                  leading: const Icon(Icons.open_in_new_outlined),
                  onTap: () => _chooseOpenMode(context, ref, settings),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.https_outlined),
                  title: const Text('强制 HTTPS'),
                  subtitle: const Text('无协议域名默认补 https；http 链接会提示风险'),
                  value: settings.forceHttps,
                  onChanged: (value) async {
                    await ref
                        .read(conversationLocalSettingsProvider)
                        .setChatLinkForceHttps(userId, value);
                    ref.invalidate(chatLinkSettingsProvider(userId));
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseOpenMode(
    BuildContext context,
    WidgetRef ref,
    ChatLinkSettings settings,
  ) async {
    final mode = await showModalBottomSheet<ChatLinkOpenMode>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ChatLinkOpenMode.values)
              ListTile(
                leading: Icon(
                  mode == settings.openMode
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                ),
                title: Text(mode.label),
                onTap: () => Navigator.of(context).pop(mode),
              ),
          ],
        ),
      ),
    );
    if (mode == null) return;
    await ref
        .read(conversationLocalSettingsProvider)
        .setChatLinkOpenMode(userId, mode);
    ref.invalidate(chatLinkSettingsProvider(userId));
  }
}

class _AppSection extends ConsumerWidget {
  const _AppSection({
    required this.themeModeText,
    required this.strings,
    required this.onChooseThemeMode,
    required this.onOpenApiSettings,
    required this.onCreateMailPackage,
    required this.onDecryptMailPackage,
  });

  final String Function(ThemeMode mode) themeModeText;
  final AppStrings strings;
  final VoidCallback onChooseThemeMode;
  final VoidCallback onOpenApiSettings;
  final VoidCallback onCreateMailPackage;
  final VoidCallback onDecryptMailPackage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apiBaseUrl = ref.watch(apiBaseUrlControllerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return Column(
      children: [
        SettingsGroup(
          title: '',
          children: [
            SettingsRow(
              title: strings.themeModeTitle,
              subtitle: themeModeText(themeMode),
              leading: const Icon(Icons.palette_outlined),
              onTap: onChooseThemeMode,
            ),
            SettingsRow(
              title: strings.backendApiSettings,
              subtitle: apiBaseUrl,
              leading: const Icon(Icons.cloud_outlined),
              onTap: onOpenApiSettings,
            ),
            SettingsRow(
              title: strings.languageSettings,
              subtitle: strings.languageOptionLabel(
                ref.watch(appLanguageControllerProvider),
              ),
              leading: const Icon(Icons.language_outlined),
              onTap: () => showAppLanguageDialog(context, ref),
            ),
            SettingsRow(
              title: strings.notificationsTitle,
              subtitle: strings.notificationsSubtitle,
              leading: const Icon(Icons.notifications_outlined),
              onTap: () => context.push('/notification-settings'),
            ),
            SettingsRow(
              title: strings.createMailPackageTitle,
              subtitle: strings.createMailPackageSubtitle,
              leading: const Icon(Icons.lock_outline),
              onTap: onCreateMailPackage,
            ),
            SettingsRow(
              title: strings.decryptMailPackageTitle,
              subtitle: strings.decryptMailPackageSubtitle,
              leading: const Icon(Icons.lock_open_outlined),
              onTap: onDecryptMailPackage,
            ),
          ],
        ),
        const _MailModeAppRows(),
      ],
    );
  }
}

class _CreateMailPackagePage extends ConsumerStatefulWidget {
  const _CreateMailPackagePage();

  @override
  ConsumerState<_CreateMailPackagePage> createState() =>
      _CreateMailPackagePageState();
}

class _CreateMailPackagePageState
    extends ConsumerState<_CreateMailPackagePage> {
  final _messageController = TextEditingController();
  final _senderController = TextEditingController();
  final _publicKeyController = TextEditingController();
  MailboxPublicKeyPackage? _recipientPublicKey;
  bool _creating = false;

  @override
  void dispose() {
    _messageController.dispose();
    _senderController.dispose();
    _publicKeyController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final user = ref.read(sessionControllerProvider).user;
    final message = _messageController.text.trim();
    final recipientPublicKey = _publicKeyController.text.trim();
    if (user == null || message.isEmpty || recipientPublicKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写内容并导入收件人公钥')),
      );
      return;
    }
    setState(() => _creating = true);
    try {
      final parsedRecipient = _parseRecipientPublicKey(recipientPublicKey);
      if (parsedRecipient == null) return;
      final material =
          await ref.read(identityKeyManagerProvider).readMaterial();
      if (material == null) {
        throw StateError('Missing local private key.');
      }
      final sender = _senderController.text.trim().isEmpty
          ? user.email
          : _senderController.text.trim();
      final myPublicKey = ref
          .read(mailboxPackageServiceProvider)
          .buildPublicKeyPackage(user: user, record: material.record);
      final package =
          await ref.read(mailboxPackageServiceProvider).buildChatMessagePackage(
                message: message,
                sender: sender,
                sequence: 1,
                recipientPublicKeyPackageJson: parsedRecipient.rawJson,
                senderKeyMaterial: material,
                senderPublicKeyPackageJson: myPublicKey,
              );
      await FilePicker.platform.saveFile(
        dialogTitle: '保存加密包',
        fileName:
            '${package.packageId}${MailboxPackageService.attachmentExtension}',
        bytes: Uint8List.fromList(package.bytes),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('加密包已创建')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('创建失败：$error')),
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  MailboxPublicKeyPackage? _parseRecipientPublicKey(String text) {
    try {
      return ref
          .read(mailboxPackageServiceProvider)
          .parsePublicKeyPackage(text.trim());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('不是正确的公钥')),
        );
      }
      return null;
    }
  }

  void _setRecipientPublicKey(String text) {
    final parsed = _parseRecipientPublicKey(text);
    if (parsed == null) return;
    setState(() {
      _recipientPublicKey = parsed;
      _publicKeyController.text = parsed.rawJson;
      _publicKeyController.selection = TextSelection.collapsed(
        offset: _publicKeyController.text.length,
      );
    });
  }

  Future<void> _scanRecipientPublicKey() async {
    final raw = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => const _RecipientPublicKeyScanPage(),
      ),
    );
    if (raw == null || raw.trim().isEmpty) return;
    _setRecipientPublicKey(raw);
  }

  Future<void> _importRecipientPublicKeyFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['e2eepub', 'json', 'txt'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.first;
    final bytes = picked.bytes ??
        (picked.path == null ? null : await File(picked.path!).readAsBytes());
    if (bytes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('不是正确的公钥')),
      );
      return;
    }
    _setRecipientPublicKey(utf8.decode(bytes));
  }

  Future<void> _pasteRecipientPublicKey() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text?.trim();
    if (text == null || text.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('剪贴板没有可用的公钥内容')),
      );
      return;
    }
    _setRecipientPublicKey(text);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionControllerProvider).user;
    if (_senderController.text.isEmpty && user?.email.isNotEmpty == true) {
      _senderController.text = user!.email;
    }
    return _SectionScaffold(
      title: '创建加密包',
      child: SettingsGroup(
        title: '',
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _senderController,
                  decoration: const InputDecoration(labelText: '发送方标识'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _messageController,
                  minLines: 5,
                  maxLines: 10,
                  decoration: const InputDecoration(labelText: '加密内容'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _publicKeyController,
                  minLines: 5,
                  maxLines: 10,
                  decoration: const InputDecoration(
                    labelText: '收件人公钥包',
                    hintText: '粘贴 .e2eepub 文件内容',
                  ),
                  onChanged: (_) => setState(() => _recipientPublicKey = null),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _scanRecipientPublicKey,
                      icon: const Icon(Icons.qr_code_scanner_outlined),
                      label: const Text('扫码'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _importRecipientPublicKeyFile,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('导入文件'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _pasteRecipientPublicKey,
                      icon: const Icon(Icons.content_paste_outlined),
                      label: const Text('粘贴输入'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_outlined,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '请仔细核对收件人公钥，错误的公钥可能导致收件人无法解密或被他人窃取解密',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_recipientPublicKey != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '已导入：${_recipientPublicKey!.displayName.isEmpty ? _recipientPublicKey!.userId : _recipientPublicKey!.displayName}\n指纹：${_recipientPublicKey!.publicFingerprint}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _creating ? null : _create,
                  icon: _creating
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.inventory_2_outlined),
                  label: const Text('创建加密包'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipientPublicKeyScanPage extends StatefulWidget {
  const _RecipientPublicKeyScanPage();

  @override
  State<_RecipientPublicKeyScanPage> createState() =>
      _RecipientPublicKeyScanPageState();
}

class _RecipientPublicKeyScanPageState
    extends State<_RecipientPublicKeyScanPage> {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickFromGallery() async {
    final picked = await KeyBackupFileHelper.pickImageFromGallery();
    if (picked == null) return;
    final capture = await _controller.analyzeImage(picked.path);
    final raw = _firstQrValue(capture);
    if (raw == null || raw.trim().isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('不是正确的公钥')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(raw);
  }

  String? _firstQrValue(BarcodeCapture? capture) {
    if (capture == null || capture.barcodes.isEmpty) return null;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && raw.trim().isNotEmpty) return raw;
    }
    return null;
  }

  Future<void> _handleCapture(BarcodeCapture capture) async {
    if (_handled) return;
    final raw = _firstQrValue(capture);
    if (raw == null) return;
    _handled = true;
    await _controller.stop();
    if (!mounted) return;
    Navigator.of(context).pop(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描收件人公钥'),
        actions: [
          IconButton(
            tooltip: '从相册选择',
            onPressed: _pickFromGallery,
            icon: const Icon(Icons.photo_library_outlined),
          ),
        ],
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: _handleCapture,
      ),
    );
  }
}

final _mailModeAppRowsRefreshProvider = StateProvider<int>((ref) => 0);

class _MailModeAppRows extends ConsumerWidget {
  const _MailModeAppRows();

  Future<bool> _confirmEnable(BuildContext context) async {
    return await showModalBottomSheet<bool>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (context) => const _MailModeConsentSheet(),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(_mailModeAppRowsRefreshProvider);
    final userId = ref.watch(sessionControllerProvider).user?.id;
    if (userId == null) return const SizedBox.shrink();
    final settings = ref.watch(conversationLocalSettingsProvider);
    return FutureBuilder<bool>(
      future: settings.mailModeEnabled(userId),
      builder: (context, snapshot) {
        final enabled = snapshot.data ?? false;
        return SettingsGroup(
          title: '',
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.alternate_email_outlined),
              title: const Text('邮件模式'),
              subtitle: Text(
                enabled ? '已开启，底部栏显示邮箱入口' : '关闭，底部栏隐藏邮箱入口',
              ),
              value: enabled,
              onChanged: (value) async {
                if (value && !await _confirmEnable(context)) return;
                await settings.setMailModeEnabled(userId, value);
                ref.invalidate(mailModeEnabledProvider(userId));
                ref.read(_mailModeAppRowsRefreshProvider.notifier).state++;
              },
            ),
          ],
        );
      },
    );
  }
}

class _MailModeConsentSheet extends StatefulWidget {
  const _MailModeConsentSheet();

  @override
  State<_MailModeConsentSheet> createState() => _MailModeConsentSheetState();
}

class _MailModeConsentSheetState extends State<_MailModeConsentSheet> {
  static const _heightFactor = 0.97;

  final _controller = PageController();
  var _index = 0;

  static const _pages = [
    (
      icon: Icons.alternate_email_outlined,
      title: '开启邮件模式',
      body: '邮件模式会在底部栏显示邮箱入口，用于通过邮箱收发加密载荷。它是实验入口，不应被理解为生产级安全能力。',
    ),
    (
      icon: Icons.warning_amber_outlined,
      title: '理解邮件元数据',
      body: '邮件服务商可能记录发件人、收件人、时间、IP、主题等元数据。端到端加密只能保护消息内容，不能隐藏所有邮件网络痕迹。',
    ),
    (
      icon: Icons.settings_outlined,
      title: '后续配置位置',
      body: '开启后进入底部栏的“邮箱”，可以添加邮箱账号、测试 SMTP/IMAP 连通性、管理邮箱模式联系人和发送偏好。',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * _heightFactor,
          width: double.infinity,
          child: Card(
            margin: EdgeInsets.zero,
            color: colorScheme.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 6),
                Expanded(
                  child: PageView.builder(
                    controller: _controller,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _pages.length,
                    onPageChanged: (value) => setState(() => _index = value),
                    itemBuilder: (context, index) {
                      final page = _pages[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            const SizedBox(height: 24),
                            Icon(
                              page.icon,
                              size: 64,
                              color: colorScheme.onSurface,
                            ),
                            const SizedBox(height: 22),
                            Text(
                              page.title,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colorScheme.onSurface,
                                height: 1.18,
                                fontSize: 28,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              page.body,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                height: 1.7,
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 16,
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 16,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton(
                        onPressed: _index == _pages.length - 1
                            ? () => Navigator.of(context).pop(true)
                            : () => _goToPage(_index + 1),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        child: Text(
                          _index == _pages.length - 1 ? '了解风险并开启' : '继续',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () {
                          if (_index == 0) {
                            Navigator.of(context).pop(false);
                          } else {
                            _goToPage(_index - 1);
                          }
                        },
                        child: Text(_index == 0 ? '取消' : '返回上一页'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StorageSection extends StatelessWidget {
  const _StorageSection({
    required this.onOpenStorageDetails,
    required this.onClearCache,
  });

  final VoidCallback onOpenStorageDetails;
  final VoidCallback onClearCache;

  @override
  Widget build(BuildContext context) {
    return SettingsGroup(
      title: '',
      children: [
        SettingsRow(
          title: '存储详情',
          subtitle: '查看空间占用与缓存大小',
          leading: const Icon(Icons.analytics_outlined),
          onTap: onOpenStorageDetails,
        ),
        SettingsRow(
          title: '清理缓存',
          subtitle: '清理本机聊天缓存与下载缓存',
          leading: const Icon(Icons.cleaning_services_outlined),
          onTap: onClearCache,
        ),
      ],
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection({
    required this.onCheckUpdate,
    required this.onOpenRelatedDocuments,
    required this.onOpenRewardDeveloper,
    required this.onOpenDeveloperInfo,
  });

  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenRelatedDocuments;
  final VoidCallback onOpenRewardDeveloper;
  final VoidCallback onOpenDeveloperInfo;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SettingsGroup(
          title: '',
          children: [
            const SettingsRow(
              title: '软件版本',
              subtitle: appVersion,
              leading: Icon(Icons.info_outline),
            ),
            SettingsRow(
              title: '检查更新',
              subtitle: PlatformInfo.isAndroid ? '检查并下载新版本' : '当前平台暂不支持',
              leading: const Icon(Icons.system_update_outlined),
              onTap: onCheckUpdate,
            ),
            SettingsRow(
              title: '相关文档',
              subtitle: 'HTML 预留：assets/about/related_documents.html',
              leading: const Icon(Icons.description_outlined),
              onTap: onOpenRelatedDocuments,
            ),
            SettingsRow(
              title: '打赏开发者',
              subtitle: 'HTML 预留：assets/about/reward_developer.html',
              leading: const Icon(Icons.volunteer_activism_outlined),
              onTap: onOpenRewardDeveloper,
            ),
            SettingsRow(
              title: '关于开发者',
              subtitle: '开发人员：MysteryPaw Team｜项目官网：https://example.com',
              leading: const Icon(Icons.groups_outlined),
              onTap: onOpenDeveloperInfo,
            ),
          ],
        ),
      ],
    );
  }
}

class _HtmlAssetPlaceholderPage extends StatefulWidget {
  const _HtmlAssetPlaceholderPage({
    required this.title,
    required this.assetPath,
  });

  final String title;
  final String assetPath;

  @override
  State<_HtmlAssetPlaceholderPage> createState() =>
      _HtmlAssetPlaceholderPageState();
}

class _HtmlAssetPlaceholderPageState extends State<_HtmlAssetPlaceholderPage> {
  late final WebViewController _controller;
  var _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() {
                _loading = false;
                _error = error.description;
              });
            }
          },
        ),
      );
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _controller.loadFlutterAsset(widget.assetPath);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (_error != null)
            ColoredBox(
              color: isDark ? Colors.black : const Color(0xFFF2F2F7),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    '无法渲染 HTML 文件：${widget.assetPath}\n$_error',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DeveloperInfoPage extends StatelessWidget {
  const _DeveloperInfoPage();

  @override
  Widget build(BuildContext context) {
    return _SectionScaffold(
      title: '关于开发者',
      child: SettingsGroup(
        title: '',
        children: const [
          SettingsRow(
            title: '开发团队',
            subtitle: 'MysteryPaw Team（占位）',
            leading: Icon(Icons.groups_outlined),
          ),
          SettingsRow(
            title: '核心开发',
            subtitle: 'Flutter / Worker / 安全工程（占位）',
            leading: Icon(Icons.code_outlined),
          ),
          SettingsRow(
            title: '项目官网',
            subtitle: 'https://example.com',
            leading: Icon(Icons.language_outlined),
          ),
          SettingsRow(
            title: '联系邮箱',
            subtitle: 'dev@example.com',
            leading: Icon(Icons.mail_outline),
          ),
        ],
      ),
    );
  }
}

class _StorageDetailsPageV2 extends ConsumerStatefulWidget {
  const _StorageDetailsPageV2();

  @override
  ConsumerState<_StorageDetailsPageV2> createState() =>
      _StorageDetailsPageV2State();
}

class _StorageDetailsDataV2 {
  const _StorageDetailsDataV2({
    required this.essential,
    required this.fileSystemTotal,
    required this.chatStats,
    required this.updateApkBytes,
    required this.updateApkCount,
    required this.deviceTotal,
    required this.nativeAppTotal,
  });

  final int essential;
  final int fileSystemTotal;
  final ConversationCacheStorageStats chatStats;
  final int updateApkBytes;
  final int updateApkCount;
  final int? deviceTotal;
  final int? nativeAppTotal;

  int get displayedTotal => nativeAppTotal ?? fileSystemTotal;
}

class _StorageDetailsPageV2State extends ConsumerState<_StorageDetailsPageV2> {
  static const MethodChannel _storageChannel = MethodChannel('e2ee/storage');
  late Future<_StorageDetailsDataV2> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  static String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }

  Future<int?> _deviceTotalBytes() async {
    try {
      return await _storageChannel.invokeMethod<int>('getTotalStorageBytes');
    } catch (_) {
      return null;
    }
  }

  Future<int?> _nativeAppBytes() async {
    try {
      return await _storageChannel.invokeMethod<int>('getAppStorageBytes');
    } catch (_) {
      return null;
    }
  }

  Future<int> _dirSize(Directory dir) async {
    if (!await dir.exists()) return 0;
    var size = 0;
    await for (final entity in dir.list(followLinks: false)) {
      try {
        if (entity is File) {
          size += await entity.length();
        } else if (entity is Directory) {
          size += await _dirSize(entity);
        }
      } catch (_) {}
    }
    return size;
  }

  Future<_StorageDetailsDataV2> _load() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    final emptyStats = const ConversationCacheStorageStats(
      conversationListBytes: 0,
      encryptedMessageBytes: 0,
      plaintextMessageBytes: 0,
      attachmentBytes: 0,
      hiddenConversationBytes: 0,
    );
    if (userId == null) {
      return _StorageDetailsDataV2(
        essential: 0,
        fileSystemTotal: 0,
        chatStats: emptyStats,
        updateApkBytes: 0,
        updateApkCount: 0,
        deviceTotal: null,
        nativeAppTotal: null,
      );
    }
    final chatStats = await ref
        .read(conversationCacheRepositoryProvider)
        .storageStats(userId);
    final updateService = UpdateService();
    final cachedApks = await updateService.listCachedApks();
    final updateApkBytes = cachedApks.fold<int>(
      0,
      (sum, item) => sum + (item['size'] as int? ?? 0),
    );
    final supportDir = await getApplicationSupportDirectory();
    final docsDir = await getApplicationDocumentsDirectory();
    final tempDir = await getTemporaryDirectory();
    final fileSystemTotal = await _dirSize(supportDir) +
        await _dirSize(docsDir) +
        await _dirSize(tempDir);
    final nativeAppTotal = await _nativeAppBytes();
    final displayedTotal = nativeAppTotal ?? fileSystemTotal;
    return _StorageDetailsDataV2(
      essential:
          (displayedTotal - chatStats.total - updateApkBytes).clamp(
        0,
        displayedTotal,
      ),
      fileSystemTotal: fileSystemTotal,
      chatStats: chatStats,
      updateApkBytes: updateApkBytes,
      updateApkCount: cachedApks.length,
      deviceTotal: await _deviceTotalBytes(),
      nativeAppTotal: nativeAppTotal,
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _clear({
    required String title,
    required String message,
    required Future<void> Function(String userId) action,
  }) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await action(userId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清理本地数据')),
    );
    await _refresh();
  }

  Future<void> _clearUpdateApks() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('删除更新安装包？'),
            content: const Text('会删除本机缓存的更新安装包，重新检查更新时可以再次下载。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    final freedBytes = await UpdateService().clearCache();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已删除更新安装包，释放 ${_fmt(freedBytes)}')),
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return _SectionScaffold(
      title: '存储详情',
      child: FutureBuilder<_StorageDetailsDataV2>(
        future: _future,
        builder: (context, snapshot) {
          const emptyStats = ConversationCacheStorageStats(
            conversationListBytes: 0,
            encryptedMessageBytes: 0,
            plaintextMessageBytes: 0,
            attachmentBytes: 0,
            hiddenConversationBytes: 0,
          );
          final data = snapshot.data ??
              const _StorageDetailsDataV2(
                essential: 0,
                fileSystemTotal: 0,
                chatStats: emptyStats,
                updateApkBytes: 0,
                updateApkCount: 0,
                deviceTotal: null,
                nativeAppTotal: null,
          );
          final ratio = (data.deviceTotal != null && data.deviceTotal! > 0)
              ? (data.displayedTotal / data.deviceTotal!).clamp(0.0, 1.0)
              : 0.0;
          final repo = ref.read(conversationCacheRepositoryProvider);
          return SettingsGroup(
            title: '',
            children: [
              ListTile(
                leading: const Icon(Icons.pie_chart_outline),
                title: const Text('App 占用 / 手机总存储'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(value: ratio),
                      const SizedBox(height: 6),
                      Text(
                        data.deviceTotal == null
                            ? '${_fmt(data.displayedTotal)} / 无法读取总存储'
                            : '${_fmt(data.displayedTotal)} / ${_fmt(data.deviceTotal!)}',
                      ),
                    ],
                  ),
                ),
              ),
              SettingsRow(
                title: '应用占用',
                subtitle: data.nativeAppTotal == null
                    ? '${_fmt(data.fileSystemTotal)}（系统未返回 App 总占用）'
                    : _fmt(data.nativeAppTotal!),
                leading: const Icon(Icons.sd_storage_outlined),
              ),
              SettingsRow(
                title: '必要文件',
                subtitle: _fmt(data.essential),
                leading: const Icon(Icons.security_outlined),
              ),
              SettingsRow(
                title: '更新安装包',
                subtitle: data.updateApkCount == 0
                    ? '0 B'
                    : data.updateApkCount == 1
                        ? _fmt(data.updateApkBytes)
                        : '${_fmt(data.updateApkBytes)}（${data.updateApkCount} 个）',
                leading: const Icon(Icons.system_update_outlined),
                trailing: TextButton(
                  onPressed: data.updateApkBytes == 0
                      ? null
                      : _clearUpdateApks,
                  child: const Text('删除'),
                ),
              ),
              SettingsRow(
                title: '会话列表缓存',
                subtitle: _fmt(data.chatStats.conversationListBytes),
                leading: const Icon(Icons.forum_outlined),
              ),
              SettingsRow(
                title: '聊天附件本地缓存',
                subtitle: _fmt(data.chatStats.attachmentBytes),
                leading: const Icon(Icons.attach_file),
                trailing: TextButton(
                  onPressed: data.chatStats.attachmentBytes == 0
                      ? null
                      : () => _clear(
                            title: '删除本地附件缓存？',
                            message: '会删除聊天里下载到本机的附件缓存，需要时可重新下载。',
                            action: repo.clearAttachmentBytes,
                          ),
                  child: const Text('删除'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class StorageDetailsPageDeprecated extends ConsumerWidget {
  const StorageDetailsPageDeprecated({super.key});
  static const MethodChannel _storageChannel = MethodChannel('e2ee/storage');

  static String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }

  Future<int?> _deviceTotalBytes() async {
    try {
      return await _storageChannel.invokeMethod<int>('getTotalStorageBytes');
    } catch (_) {
      return null;
    }
  }

  Future<int> _dirSize(Directory dir) async {
    if (!await dir.exists()) {
      return 0;
    }

    var size = 0;

    await for (final entity in dir.list(followLinks: false)) {
      try {
        if (entity is File) {
          final length = await entity.length();
          size = size + length;
        } else if (entity is Directory) {
          final childSize = await _dirSize(entity);
          size = size + childSize;
        }
      } catch (_) {
        // 忽略无权限、文件已删除、缓存目录异常等情况
      }
    }

    return size;
  }

  Future<({int essential, int cache, int total, int? deviceTotal})> _load(
      WidgetRef ref) async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) {
      return (essential: 0, cache: 0, total: 0, deviceTotal: null);
    }
    final cacheRepo = ref.read(conversationCacheRepositoryProvider);
    final conversations = await cacheRepo.readConversations(userId);
    var cacheBytes = utf8
        .encode(jsonEncode(conversations.map((e) => e.toJson()).toList()))
        .length;
    for (final c in conversations) {
      final messages = await cacheRepo.readMessages(userId, c.id);
      cacheBytes += utf8
          .encode(jsonEncode(messages.map((e) => e.toJson()).toList()))
          .length;
      final plaintext = await cacheRepo.readPlaintextIndex(userId, c.id);
      cacheBytes += utf8.encode(jsonEncode(plaintext)).length;
    }
    final supportDir = await getApplicationSupportDirectory();
    final docsDir = await getApplicationDocumentsDirectory();
    final tempDir = await getTemporaryDirectory();
    final totalBytes = await _dirSize(supportDir) +
        await _dirSize(docsDir) +
        await _dirSize(tempDir);
    final essentialBytes = (totalBytes - cacheBytes).clamp(0, totalBytes);
    return (
      essential: essentialBytes,
      cache: cacheBytes,
      total: totalBytes,
      deviceTotal: await _deviceTotalBytes(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SectionScaffold(
      title: '存储详情',
      child: FutureBuilder<
          ({int essential, int cache, int total, int? deviceTotal})>(
        future: _load(ref),
        builder: (context, snapshot) {
          final data = snapshot.data ??
              (essential: 0, cache: 0, total: 0, deviceTotal: null);
          final ratio = (data.deviceTotal != null && data.deviceTotal! > 0)
              ? (data.total / data.deviceTotal!).clamp(0.0, 1.0)
              : 0.0;
          return SettingsGroup(
            title: '',
            children: [
              ListTile(
                leading: const Icon(Icons.pie_chart_outline),
                title: const Text('App 占用 / 手机总存储'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LinearProgressIndicator(value: ratio),
                      const SizedBox(height: 6),
                      Text(
                        data.deviceTotal == null
                            ? '${_fmt(data.total)} / 无法读取总存储'
                            : '${_fmt(data.total)} / ${_fmt(data.deviceTotal!)}',
                      ),
                    ],
                  ),
                ),
              ),
              SettingsRow(
                  title: '应用占用（估算）',
                  subtitle: _fmt(data.total),
                  leading: const Icon(Icons.sd_storage_outlined)),
              SettingsRow(
                  title: '必要文件',
                  subtitle: _fmt(data.essential),
                  leading: const Icon(Icons.security_outlined)),
              SettingsRow(
                  title: '缓存',
                  subtitle: _fmt(data.cache),
                  leading: const Icon(Icons.cleaning_services_outlined)),
            ],
          );
        },
      ),
    );
  }
}

class _DownloadProgressDialog extends StatefulWidget {
  const _DownloadProgressDialog({
    required this.apkUrl,
    required this.versionCheckService,
    required this.onDownloadComplete,
    required this.onError,
  });

  final String apkUrl;
  final VersionCheckService versionCheckService;
  final void Function(String apkPath) onDownloadComplete;
  final void Function(String error) onError;

  @override
  State<_DownloadProgressDialog> createState() =>
      _DownloadProgressDialogState();
}

class _DownloadProgressDialogState extends State<_DownloadProgressDialog> {
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_download());
  }

  Future<void> _download() async {
    try {
      final apkPath = await widget.versionCheckService.downloadApk(
        apkUrl: widget.apkUrl,
        onProgress: (received, total) {
          if (!mounted || total <= 0) return;
          setState(() => _progress = received / total);
        },
      );
      if (!mounted) return;
      if (apkPath == null || apkPath.isEmpty) {
        widget.onError('下载失败');
        return;
      }
      widget.onDownloadComplete(apkPath);
    } catch (error) {
      if (!mounted) return;
      widget.onError(error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('下载更新'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: _progress <= 0 ? null : _progress),
          const SizedBox(height: 12),
          Text('${(_progress * 100).toStringAsFixed(0)}%'),
        ],
      ),
    );
  }
}
