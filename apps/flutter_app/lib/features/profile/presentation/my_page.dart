// ignore_for_file: unused_element, unused_element_parameter

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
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
import '../../../i18n/app_language.dart';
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
import 'related_document_reader.dart';
import 'profile_navigation_state.dart';

const List<int> _autoDownloadSizeOptions = <int>[
  0,
  1 * 1024 * 1024,
  5 * 1024 * 1024,
  10 * 1024 * 1024,
  20 * 1024 * 1024,
  50 * 1024 * 1024,
];

const String _rewardDeveloperUpdatedAt = '2026-06-06';
const String _usdtEthAddress = '0xb8D0364EC828bdf4aB6A05a52B363421dD2A42E6';
const String _developerWebsiteUrl = 'https://mysterypaw.dpdns.org';
const int _mailModeDocumentIndex = 3;
const String _mailModeDocumentSectionId = 'risk_overview';

const List<_DeveloperProfile> _developerRoster = <_DeveloperProfile>[
  _DeveloperProfile(
    name: 'MysteryPaw Team',
    role: '项目团队',
    summary:
        'MysteryPaw 团队负责匿爪项目的整体维护和更新迭代，欢迎访问我们的官网 https://mysterypaw.dpdns.org 了解更多信息。',
  ),
  _DeveloperProfile(
    name: '明时',
    role: '开发',
    summary: '主体开发及相关测试。',
  ),
  _DeveloperProfile(
    name: 'KursliMeow',
    role: '总监',
    summary: '负责项目的前期部分筹划以及改进建议提出，参与所有内测并反馈改进。',
  ),
  _DeveloperProfile(
    name: 'Amosed',
    role: '测试',
    summary: '负责匿爪的大部分前期测试以及bug反馈，以及老系统设备测试。',
  ),
];

const List<_DocumentEntry> _relatedDocumentEntries = <_DocumentEntry>[
  _DocumentEntry(
    title: '免责声明与服务边界',
    subtitle: '项目定位、非承诺事项、地区边界与使用前提',
    updatedAt: '2026-06-06',
    pdfAssetPath: null,
    docxAssetPath: null,
    sections: <_DocumentSection>[
      _DocumentSection(
        id: 'positioning',
        title: '1. 项目定位',
        summary: '说明项目当前阶段、适用范围和整体定位。',
      ),
      _DocumentSection(
        id: 'non_commitments',
        title: '2. 非承诺事项',
        summary: '列出不构成会员、客服、技术支持、功能承诺等边界。',
      ),
      _DocumentSection(
        id: 'regional_scope',
        title: '3. 地区服务边界',
        summary: '说明官方服务对中国大陆地区用户不承诺支持或可用性。',
      ),
      _DocumentSection(
        id: 'compliance',
        title: '4. 合规与自担风险',
        summary: '提醒用户确认自身行为合法合规，并自行承担相应责任。',
      ),
    ],
  ),
  _DocumentEntry(
    title: '匿爪白皮书',
    subtitle: '产品目标、架构原则、安全边界与后续规划',
    updatedAt: '2026-06-06',
    pdfAssetPath: 'assets/about/nikua_whitepaper.pdf',
    docxAssetPath: 'assets/about/nikua_whitepaper.docx',
    sections: <_DocumentSection>[
      _DocumentSection(
        id: 'vision',
        title: '1. 产品目标',
        summary: '说明产品想解决的问题、目标人群和设计取向。',
      ),
      _DocumentSection(
        id: 'architecture',
        title: '2. 架构与数据流',
        summary: '介绍 Flutter 客户端、Worker 后端与同步/附件机制。',
      ),
      _DocumentSection(
        id: 'security',
        title: '3. 安全边界',
        summary: '解释当前 E2EE 范围、服务端职责和不应过度承诺的部分。',
      ),
      _DocumentSection(
        id: 'roadmap',
        title: '4. 路线与限制',
        summary: '记录当前限制、已知问题和后续演进方向。',
      ),
    ],
  ),
];

const List<_DonationMethod> _activeDonationMethods = <_DonationMethod>[
  _DonationMethod(
    title: '微信',
    subtitle: '将你的微信收款码图片放到这个路径后即可显示',
    assetPath: 'assets/about/donate_wechat.png',
    assetHint: 'assets/about/donate_wechat.png',
    details: '建议放 1:1 的静态收款码图片，便于用户保存后直接识别。',
  ),
  _DonationMethod(
    title: '支付宝',
    subtitle: '将你的支付宝收款码图片放到这个路径后即可显示',
    assetPath: 'assets/about/donate_alipay.png',
    assetHint: 'assets/about/donate_alipay.png',
    details: '建议放 1:1 的静态收款码图片，便于用户保存后直接识别。',
  ),
];

// Future donation methods:
// const _DonationMethod(
//   title: 'USDT',
//   subtitle: 'TRC20 / ERC20 地址、二维码或钱包备注',
//   assetPath: 'assets/about/donate_usdt.png',
//   assetHint: 'assets/about/donate_usdt.png',
//   details: '在这里填写链名、地址或转账备注。',
// ),
// const _DonationMethod(
//   title: 'Bitcoin',
//   subtitle: 'BTC 地址或闪电网络收款方式',
//   assetPath: 'assets/about/donate_btc.png',
//   assetHint: 'assets/about/donate_btc.png',
// ),

String _formatLimitLabel(int bytes) {
  if (bytes <= 0) return '不启用自动下载';
  if (bytes >= 1024 * 1024) {
    return '小于 ${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
  }
  return '小于 ${(bytes / 1024).toStringAsFixed(0)} KB';
}

String _formatAutoDownloadLabel(int bytes) {
  if (bytes <= 0) return '不启用自动下载';
  return '${_formatLimitLabel(bytes)}时自动下载';
}

String? _resolveDocumentAssetPath(BuildContext context, String? assetPath) {
  if (assetPath == null || assetPath.isEmpty) return null;
  if (!assetPath.contains('assets/about/nikua_whitepaper.')) {
    return assetPath;
  }
  final locale = Localizations.localeOf(context);
  final suffix = switch (AppLanguage.resolve(locale)) {
    AppLanguage.simplifiedChinese => '',
    AppLanguage.traditionalChinese => '_zh-Hant',
    AppLanguage.english => '_en',
    AppLanguage.japanese => '_ja',
  };
  if (suffix.isEmpty) {
    return assetPath;
  }
  final dotIndex = assetPath.lastIndexOf('.');
  if (dotIndex <= 0) return assetPath;
  return '${assetPath.substring(0, dotIndex)}$suffix${assetPath.substring(dotIndex)}';
}

Color _profileSectionColor(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1C1C1E)
      : Colors.white;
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
                      onChooseAutoDownload: () => _chooseAutoDownload(
                        context,
                        0,
                      ),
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
                      onOpenRelatedDocuments: () =>
                          openRelatedDocumentsHome(context),
                      onOpenRewardDeveloper: () => _openSection(
                        context,
                        ref,
                        const _RewardDeveloperPageV2(),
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
  final VoidCallback onChooseAutoDownload;

  @override
  ConsumerState<_SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends ConsumerState<_SecuritySection> {
  bool? _syncToGalleryOverride;
  bool? _globalBlurOverride;

  Future<void> _setSyncToGallery(String userId, bool value) async {
    setState(() => _syncToGalleryOverride = value);
    try {
      await ref
          .read(conversationLocalSettingsProvider)
          .setSyncCapturedMediaToGallery(userId, value);
    } catch (_) {
      if (!mounted) return;
      setState(() => _syncToGalleryOverride = !value);
    }
  }

  Future<void> _setGlobalBlur(String userId, bool value) async {
    setState(() => _globalBlurOverride = value);
    try {
      await ref
          .read(conversationLocalSettingsProvider)
          .setGlobalPrivacyBlurEnabled(userId, value);
      await ref.read(screenProtectionEnabledProvider.notifier).toggle(value);
      ref
          .read(privacyProtectionControllerProvider.notifier)
          .setGlobalPrivacyBlurEnabled(value);
    } catch (_) {
      if (!mounted) return;
      setState(() => _globalBlurOverride = !value);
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
            _globalBlurOverride ?? (blurSnapshot.data ?? true);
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
                    final autoDownloadBytes = downloadSnapshot.data ?? 0;
                    return SettingsRow(
                      title: '附件自动下载',
                      subtitle: widget.autoDownloadText(autoDownloadBytes),
                      leading: const Icon(Icons.download_for_offline_outlined),
                      onTap:
                          userId == null ? null : widget.onChooseAutoDownload,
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
                        _syncToGalleryOverride ?? (syncSnapshot.data ?? false);
                    return SwitchListTile(
                      secondary: const Icon(Icons.photo_library_outlined),
                      title: const Text('拍摄后同步到相册'),
                      subtitle: const Text('仅对 App 内拍摄照片/视频生效'),
                      value: syncToGallery,
                      onChanged: userId == null
                          ? null
                          : (value) => _setSyncToGallery(userId, value),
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
                      : (value) => _setGlobalBlur(userId, value),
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

  void _openMailModeDocument() {
    unawaited(
      openRelatedDocumentChapter(
        context,
        documentIndex: _mailModeDocumentIndex,
        sectionId: _mailModeDocumentSectionId,
      ),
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
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_index == 1) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                          child: Column(
                            children: [
                              Text(
                                '警示：即使邮件内容被加密，邮箱链路上的元数据、连接信息和服务商日志仍可能暴露通信关系。',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 12,
                                  height: 1.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                onPressed: _openMailModeDocument,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 0),
                                  padding: EdgeInsets.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('了解邮箱模式相关说明与边界'),
                              ),
                            ],
                          ),
                        ),
                      ],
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
              subtitle: '免责声明与服务边界、匿爪白皮书',
              leading: const Icon(Icons.description_outlined),
              onTap: onOpenRelatedDocuments,
            ),
            SettingsRow(
              title: '打赏开发者',
              subtitle: '收款码、其他收款方式与打赏说明',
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

class _RelatedDocumentsPage extends StatelessWidget {
  const _RelatedDocumentsPage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('相关文档')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '文档中心',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '这里提供两个文档入口。进入后可以使用目录快速跳转，并通过右上角“更多”菜单下载 PDF 或 Word 版本。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final document in _relatedDocumentEntries) ...[
            _RelatedDocumentCard(document: document),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _RelatedDocumentCard extends StatelessWidget {
  const _RelatedDocumentCard({required this.document});

  final _DocumentEntry document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => _DocumentReaderPageV2(document: document),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.menu_book_outlined, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      document.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                document.subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MetaChip(label: '更新时间 ${document.updatedAt}'),
                  _MetaChip(label: '${document.sections.length} 个目录项'),
                  const _MetaChip(label: '支持 PDF / Word 下载'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentReaderPage extends StatefulWidget {
  const _DocumentReaderPage({
    required this.document,
    this.initialSectionId,
  });

  final _DocumentEntry document;
  final String? initialSectionId;

  @override
  State<_DocumentReaderPage> createState() => _DocumentReaderPageState();
}

class _DocumentReaderPageState extends State<_DocumentReaderPage> {
  late final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{
    for (final section in widget.document.sections)
      section.id: GlobalKey(debugLabel: section.id),
  };

  @override
  void initState() {
    super.initState();
    final initialSectionId = widget.initialSectionId;
    if (initialSectionId != null && initialSectionId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToSection(initialSectionId);
        }
      });
    }
  }

  Future<void> _saveAssetFile({
    required String assetPath,
    required String fileName,
    required String formatLabel,
  }) async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '下载$fileName',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$formatLabel已保存到：$savedPath')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未找到文件资源：$assetPath')),
      );
    }
  }

  void _jumpToSection(String sectionId) {
    final key = _sectionKeys[sectionId];
    final targetContext = key?.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.08,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final document = widget.document;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: Text(document.title),
        actions: [
          PopupMenuButton<_DocumentDownloadType>(
            tooltip: '更多',
            onSelected: (type) {
              switch (type) {
                case _DocumentDownloadType.pdf:
                  _saveAssetFile(
                    assetPath: document.pdfAssetPath ?? '',
                    fileName: document.pdfFileName,
                    formatLabel: 'PDF',
                  );
                case _DocumentDownloadType.word:
                  _saveAssetFile(
                    assetPath: document.docxAssetPath ?? '',
                    fileName: document.docxFileName,
                    formatLabel: 'Word',
                  );
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem<_DocumentDownloadType>(
                value: _DocumentDownloadType.pdf,
                child: Text('PDF下载'),
              ),
              PopupMenuItem<_DocumentDownloadType>(
                value: _DocumentDownloadType.word,
                child: Text('Word下载'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    document.title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    document.subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MetaChip(label: '更新时间 ${document.updatedAt}'),
                      _MetaChip(label: 'PDF: ${document.pdfAssetPath}'),
                      _MetaChip(label: 'Word: ${document.docxAssetPath}'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.list_alt_outlined, color: colorScheme.primary),
                      const SizedBox(width: 10),
                      Text(
                        '目录',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final section in document.sections)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.subdirectory_arrow_right),
                      title: Text(section.title),
                      subtitle: Text(section.summary),
                      onTap: () => _jumpToSection(section.id),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final section in document.sections) ...[
            Card(
              key: _sectionKeys[section.id],
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      section.summary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.6,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '后续如果你希望这里展示文档摘录或正文，可以继续在 `_relatedDocumentEntries` 里补充每个目录项的内容字段，或者再接入 DOCX/PDF 解析器。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _ProfileSurfacePanel extends StatelessWidget {
  const _ProfileSurfacePanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _profileSectionColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

class _RewardDeveloperPage extends StatefulWidget {
  const _RewardDeveloperPage();

  @override
  State<_RewardDeveloperPage> createState() => _RewardDeveloperPageState();
}

class _RewardDeveloperPageState extends State<_RewardDeveloperPage> {
  Future<void> _saveQrCode(_DonationMethod method) async {
    try {
      final data = await rootBundle.load(method.assetPath);
      final bytes = data.buffer.asUint8List();
      if (PlatformInfo.isWeb) {
        await FilePicker.platform.saveFile(
          dialogTitle: '保存收款码',
          fileName: method.fileName,
          bytes: bytes,
        );
      } else {
        await Gal.putImageBytes(bytes, album: 'NikuChat');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${method.title}收款码已保存')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '未找到${method.title}收款码。请先放入 ${method.assetHint}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('打赏开发者')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '更新时间：$_rewardDeveloperUpdatedAt',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '感谢你愿意支持这个项目。',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '你可以在这里放微信、支付宝或其他收款方式。当前页面已经预留好了二维码展示、保存到相册和后续新增方式的位置。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final method in _activeDonationMethods) ...[
            _DonationMethodCard(
              method: method,
              onSave: () => _saveQrCode(method),
            ),
            const SizedBox(height: 14),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '其他收款方式',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '后续你可以在这里补充虚拟货币、银行卡或其他支持方式。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '预留位置：_activeDonationMethods 常量下方的 “Future donation methods” 注释区。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                '打赏完全自愿，仅代表你愿意支持开发者。\n\n'
                '打赏不是购买服务，不包含会员、客服、技术支持、功能承诺、可用性保障或退款承诺。\n\n'
                '本项目按“现状”提供，官方服务不面向中国大陆地区用户承诺支持或可用性。请确认自身行为合法合规后再打赏。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  height: 1.75,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DonationMethodCard extends StatelessWidget {
  const _DonationMethodCard({
    required this.method,
    required this.onSave,
  });

  final _DonationMethod method;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.qr_code_2_outlined, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    method.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              method.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.55,
              ),
            ),
            if (method.details != null) ...[
              const SizedBox(height: 8),
              Text(
                method.details!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: ColoredBox(
                color: colorScheme.surfaceContainerHighest,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Image.asset(
                    method.assetPath,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.image_not_supported_outlined,
                              size: 42,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '未找到二维码图片',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              method.assetHint,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onSave,
                icon: const Icon(Icons.download_outlined),
                label: const Text('保存收款码到相册'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DonationMethod {
  const _DonationMethod({
    required this.title,
    required this.subtitle,
    required this.assetPath,
    required this.assetHint,
    this.details,
  });

  final String title;
  final String subtitle;
  final String assetPath;
  final String assetHint;
  final String? details;

  String get fileName => assetPath.split('/').last;
}

enum _DocumentDownloadType { pdf, word }

class _DocumentEntry {
  const _DocumentEntry({
    required this.title,
    required this.subtitle,
    required this.updatedAt,
    required this.pdfAssetPath,
    required this.docxAssetPath,
    required this.sections,
  });

  final String title;
  final String subtitle;
  final String updatedAt;
  final String? pdfAssetPath;
  final String? docxAssetPath;
  final List<_DocumentSection> sections;

  String get pdfFileName => (pdfAssetPath ?? '').split('/').last;
  String get docxFileName => (docxAssetPath ?? '').split('/').last;
}

class _DocumentSection {
  const _DocumentSection({
    required this.id,
    required this.title,
    required this.summary,
  });

  final String id;
  final String title;
  final String summary;
}

class _DeveloperProfile {
  const _DeveloperProfile({
    required this.name,
    required this.role,
    required this.summary,
  });

  final String name;
  final String role;
  final String summary;
}

class _DeveloperInfoPage extends StatelessWidget {
  const _DeveloperInfoPage();

  Future<void> _openWebsite(BuildContext context) async {
    final uri = Uri.parse(_developerWebsiteUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法打开项目官网')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return _SectionScaffold(
      title: '关于开发者',
      child: SettingsGroup(
        title: '',
        children: [
          SettingsRow(
            title: '开发团队',
            subtitle: '点开查看开发者名单',
            leading: const Icon(Icons.groups_outlined),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const _DeveloperRosterPageV2(),
              ),
            ),
          ),
          SettingsRow(
            title: '项目官网',
            subtitle: _developerWebsiteUrl,
            leading: const Icon(Icons.language_outlined),
            onTap: () => _openWebsite(context),
          ),
          const SettingsRow(
            title: '联系邮箱',
            subtitle: 'mysterypaw@mingshi.uk',
            leading: Icon(Icons.mail_outline),
          ),
        ],
      ),
    );
  }
}

class _DeveloperRosterPage extends StatelessWidget {
  const _DeveloperRosterPage();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('开发者名单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                '',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final developer in _developerRoster) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      developer.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _MetaChip(label: developer.role),
                    const SizedBox(height: 12),
                    Text(
                      developer.summary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _RelatedDocumentsPageV2 extends StatelessWidget {
  const _RelatedDocumentsPageV2();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('相关文档')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _ProfileSurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '文档中心',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '这里提供项目文档入口。进入后可以使用右侧目录快速定位，并通过右上角菜单下载 PDF 或 Word 版本。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final document in _relatedDocumentEntries) ...[
            _RelatedDocumentCardV2(document: document),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }
}

class _RelatedDocumentCardV2 extends StatelessWidget {
  const _RelatedDocumentCardV2({required this.document});

  final _DocumentEntry document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final supportsPdf = document.pdfAssetPath != null;
    final supportsWord = document.docxAssetPath != null;
    final supportLabel = supportsPdf && supportsWord
        ? '支持 PDF / Word 下载'
        : supportsPdf
            ? '支持 PDF 下载'
            : supportsWord
                ? '支持 Word 下载'
                : '暂无下载附件';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _profileSectionColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => _DocumentReaderPageV2(document: document),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.menu_book_outlined, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      document.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                document.subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MetaChip(label: '更新时间 ${document.updatedAt}'),
                  _MetaChip(label: '${document.sections.length} 个目录项'),
                  _MetaChip(label: supportLabel),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DocumentReaderPageV2 extends StatefulWidget {
  const _DocumentReaderPageV2({
    required this.document,
    this.initialSectionId,
  });

  final _DocumentEntry document;
  final String? initialSectionId;

  @override
  State<_DocumentReaderPageV2> createState() => _DocumentReaderPageV2State();
}

class _DocumentReaderPageV2State extends State<_DocumentReaderPageV2> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{
    for (final section in widget.document.sections)
      section.id: GlobalKey(debugLabel: 'v2_${section.id}'),
  };

  @override
  void initState() {
    super.initState();
    final initialSectionId = widget.initialSectionId;
    if (initialSectionId != null && initialSectionId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _jumpToSection(initialSectionId);
        }
      });
    }
  }

  Future<void> _saveAssetFile({
    required String assetPath,
    required String fileName,
    required String formatLabel,
  }) async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List();
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '下载 $fileName',
        fileName: fileName,
        bytes: bytes,
      );
      if (!mounted || savedPath == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$formatLabel 已保存到：$savedPath')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('未找到文件资源：$assetPath')),
      );
    }
  }

  void _jumpToSection(String sectionId) {
    final targetContext = _sectionKeys[sectionId]?.currentContext;
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.08,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  void _openSectionFromSidebar(String sectionId) {
    Navigator.of(context).maybePop();
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) {
        _jumpToSection(sectionId);
      }
    });
  }

  Widget _buildSectionSidebar(
    BuildContext context,
    _DocumentEntry document, {
    bool forDrawer = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final panel = _ProfileSurfacePanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.toc_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Text(
                '目录',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.separated(
              itemCount: document.sections.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final section = document.sections[index];
                return ListTile(
                  tileColor: colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: const Icon(Icons.subdirectory_arrow_right),
                  title: Text(section.title),
                  subtitle: Text(
                    section.summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => forDrawer
                      ? _openSectionFromSidebar(section.id)
                      : _jumpToSection(section.id),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (forDrawer) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox.expand(child: panel),
        ),
      );
    }
    return panel;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final document = widget.document;
    final resolvedPdfAssetPath =
        _resolveDocumentAssetPath(context, document.pdfAssetPath);
    final resolvedDocxAssetPath =
        _resolveDocumentAssetPath(context, document.docxAssetPath);
    final isWideLayout = MediaQuery.sizeOf(context).width >= 960;

    final contentChildren = <Widget>[
      _ProfileSurfacePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              document.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              document.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _MetaChip(label: '更新时间 ${document.updatedAt}'),
                if (resolvedPdfAssetPath != null)
                  _MetaChip(
                      label: 'PDF: ${resolvedPdfAssetPath.split('/').last}'),
                if (resolvedDocxAssetPath != null)
                  _MetaChip(
                    label: 'Word: ${resolvedDocxAssetPath.split('/').last}',
                  ),
                if (resolvedPdfAssetPath == null &&
                    resolvedDocxAssetPath == null)
                  const _MetaChip(label: '暂无可下载文件'),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (!isWideLayout) ...[
        _ProfileSurfacePanel(
          child: Row(
            children: [
              Icon(Icons.toc_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '可以点击右上角的目录按钮，快速定位到想看的章节。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    ];

    for (final section in document.sections) {
      contentChildren.add(
        Container(
          key: _sectionKeys[section.id],
          child: _ProfileSurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  section.summary,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.6,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '后续如果你希望这里直接展示正文，可以继续在 `_relatedDocumentEntries` 里补充对应章节内容，或接入 DOCX/PDF 解析器。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      contentChildren.add(const SizedBox(height: 14));
    }

    final contentList = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: contentChildren,
    );

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      endDrawer: isWideLayout
          ? null
          : Drawer(
              backgroundColor:
                  theme.brightness == Brightness.dark ? Colors.black : null,
              child: _buildSectionSidebar(context, document, forDrawer: true),
            ),
      appBar: AppBar(
        title: Text(document.title),
        actions: [
          if (!isWideLayout)
            IconButton(
              tooltip: '目录',
              onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
              icon: const Icon(Icons.toc_outlined),
            ),
          if (resolvedPdfAssetPath != null || resolvedDocxAssetPath != null)
            PopupMenuButton<_DocumentDownloadType>(
              tooltip: '更多',
              onSelected: (type) {
                switch (type) {
                  case _DocumentDownloadType.pdf:
                    if (resolvedPdfAssetPath == null) return;
                    _saveAssetFile(
                      assetPath: resolvedPdfAssetPath,
                      fileName: resolvedPdfAssetPath.split('/').last,
                      formatLabel: 'PDF',
                    );
                  case _DocumentDownloadType.word:
                    if (resolvedDocxAssetPath == null) return;
                    _saveAssetFile(
                      assetPath: resolvedDocxAssetPath,
                      fileName: resolvedDocxAssetPath.split('/').last,
                      formatLabel: 'Word',
                    );
                }
              },
              itemBuilder: (context) => [
                if (resolvedPdfAssetPath != null)
                  const PopupMenuItem<_DocumentDownloadType>(
                    value: _DocumentDownloadType.pdf,
                    child: Text('PDF下载'),
                  ),
                if (resolvedDocxAssetPath != null)
                  const PopupMenuItem<_DocumentDownloadType>(
                    value: _DocumentDownloadType.word,
                    child: Text('Word下载'),
                  ),
              ],
            ),
        ],
      ),
      body: isWideLayout
          ? Row(
              children: [
                Expanded(child: contentList),
                SizedBox(
                  width: 300,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
                    child: _buildSectionSidebar(context, document),
                  ),
                ),
              ],
            )
          : contentList,
    );
  }
}

class _RewardDeveloperPageV2 extends StatefulWidget {
  const _RewardDeveloperPageV2();

  @override
  State<_RewardDeveloperPageV2> createState() => _RewardDeveloperPageV2State();
}

class _RewardDeveloperPageV2State extends State<_RewardDeveloperPageV2> {
  Future<void> _saveQrCode(_DonationMethod method) async {
    late final Uint8List bytes;

    try {
      final data = await rootBundle.load(method.assetPath);
      bytes = data.buffer.asUint8List();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('未找到${method.title}收款码资源：${method.assetHint}'),
        ),
      );
      return;
    }

    try {
      if (PlatformInfo.isWeb) {
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: '保存收款码',
          fileName: method.fileName,
          bytes: bytes,
        );
        if (!mounted || savedPath == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${method.title}收款码已保存')),
        );
        return;
      }

      final hasAccess = await Gal.hasAccess(toAlbum: true);
      final allowed = hasAccess || await Gal.requestAccess(toAlbum: true);
      if (!allowed) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('没有相册写入权限，无法保存收款码')),
        );
        return;
      }

      await Gal.putImageBytes(
        bytes,
        album: 'NikuChat',
        name: method.fileName.split('.').first,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${method.title}收款码已保存到相册')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${method.title}收款码保存失败，请检查相册权限后重试')),
      );
    }
  }

  Future<void> _copyUsdtAddress() async {
    await Clipboard.setData(const ClipboardData(text: _usdtEthAddress));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('USDT 地址已复制')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('打赏开发者')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _ProfileSurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '更新时间：$_rewardDeveloperUpdatedAt',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '感谢你愿意支持这个项目。',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '你可以通过微信、支付宝或 USDT ETH 网络自愿支持开发者。虚拟货币转账不可撤销，请务必确认网络和地址。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          for (final method in _activeDonationMethods) ...[
            _DonationMethodCardV2(
              method: method,
              onSave: () => _saveQrCode(method),
            ),
            const SizedBox(height: 14),
          ],
          _CryptoDonationCard(onCopy: _copyUsdtAddress),
          const SizedBox(height: 14),
          _ProfileSurfacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded,
                        color: colorScheme.primary),
                    const SizedBox(width: 10),
                    Text(
                      '当前支持',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '目前支持微信、支付宝和 USDT ETH 网络。',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _ProfileSurfacePanel(
            child: Text(
              '打赏完全自愿，仅代表你愿意支持开发者。\n\n'
              '打赏不是购买服务，不包含会员、客服、技术支持、功能承诺、可用性保障或退款承诺。\n\n'
              '本项目按“现状”提供，官方服务不面向中国大陆地区用户承诺支持或可用性。请确认自身行为合法合规后再打赏。',
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.75,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CryptoDonationCard extends StatelessWidget {
  const _CryptoDonationCard({required this.onCopy});

  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _ProfileSurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'USDT',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ETH 网络 / ERC-20',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: SelectableText(
              _usdtEthAddress,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                height: 1.6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded),
            label: const Text('复制地址'),
          ),
          const SizedBox(height: 14),
          Text(
            '请仅通过 ETH / ERC-20 网络转入 USDT。\n'
            '请勿向此地址转入 NFT。\n'
            '转账前请仔细核对地址与网络，因网络选择错误或误转 NFT 造成的损失由转账方自行承担。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.65,
            ),
          ),
        ],
      ),
    );
  }
}

class _DonationMethodCardV2 extends StatelessWidget {
  const _DonationMethodCardV2({
    required this.method,
    required this.onSave,
  });

  final _DonationMethod method;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _ProfileSurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.qr_code_2_outlined, color: colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  method.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            method.subtitle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.55,
            ),
          ),
          if (method.details != null) ...[
            const SizedBox(height: 8),
            Text(
              method.details!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ColoredBox(
              color: colorScheme.surfaceContainerHighest,
              child: AspectRatio(
                aspectRatio: 1,
                child: Image.asset(
                  method.assetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) {
                    return Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.image_not_supported_outlined,
                            size: 42,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '未找到二维码图片',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            method.assetHint,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onSave,
              icon: const Icon(Icons.download_outlined),
              label: const Text('保存收款码到相册'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeveloperRosterPageV2 extends StatelessWidget {
  const _DeveloperRosterPageV2();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? Colors.black
          : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('开发者名单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _ProfileSurfacePanel(
            child: Text(
              '这里展示当前项目的开发团队成员。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final developer in _developerRoster) ...[
            _ProfileSurfacePanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    developer.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _MetaChip(label: developer.role),
                  const SizedBox(height: 12),
                  Text(
                    developer.summary,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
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
    required this.supportDirBytes,
    required this.docsDirBytes,
    required this.tempDirBytes,
    required this.chatStats,
    required this.updateApkBytes,
    required this.updateApkCount,
    required this.updateCachePath,
    required this.deviceTotal,
    required this.nativeAppTotal,
  });

  final int essential;
  final int fileSystemTotal;
  final int supportDirBytes;
  final int docsDirBytes;
  final int tempDirBytes;
  final ConversationCacheStorageStats chatStats;
  final int updateApkBytes;
  final int updateApkCount;
  final String updateCachePath;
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

  static String _percentOf(int part, int total) {
    if (total <= 0 || part <= 0) return '0%';
    return '${(part / total * 100).toStringAsFixed(1)}%';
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
        supportDirBytes: 0,
        docsDirBytes: 0,
        tempDirBytes: 0,
        chatStats: emptyStats,
        updateApkBytes: 0,
        updateApkCount: 0,
        updateCachePath: '',
        deviceTotal: null,
        nativeAppTotal: null,
      );
    }
    final chatStats = await ref
        .read(conversationCacheRepositoryProvider)
        .storageStats(userId);
    final cachedApks = await UpdateService().listCachedApks();
    final updateApkBytes = cachedApks.fold<int>(
      0,
      (sum, item) => sum + (item['size'] as int? ?? 0),
    );
    final supportDir = await getApplicationSupportDirectory();
    final docsDir = await getApplicationDocumentsDirectory();
    final tempDir = await getTemporaryDirectory();
    final supportDirBytes = await _dirSize(supportDir);
    final docsDirBytes = await _dirSize(docsDir);
    final tempDirBytes = await _dirSize(tempDir);
    final fileSystemTotal = supportDirBytes + docsDirBytes + tempDirBytes;
    final nativeAppTotal = await _nativeAppBytes();
    final displayedTotal = nativeAppTotal ?? fileSystemTotal;
    return _StorageDetailsDataV2(
      essential: (displayedTotal - chatStats.total - updateApkBytes).clamp(
        0,
        displayedTotal,
      ),
      fileSystemTotal: fileSystemTotal,
      supportDirBytes: supportDirBytes,
      docsDirBytes: docsDirBytes,
      tempDirBytes: tempDirBytes,
      chatStats: chatStats,
      updateApkBytes: updateApkBytes,
      updateApkCount: cachedApks.length,
      updateCachePath: '${supportDir.path}${Platform.pathSeparator}updates',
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
            content: const Text('会删除本机缓存的更新安装包，需要时可以重新下载。'),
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
                supportDirBytes: 0,
                docsDirBytes: 0,
                tempDirBytes: 0,
                chatStats: emptyStats,
                updateApkBytes: 0,
                updateApkCount: 0,
                updateCachePath: '',
                deviceTotal: null,
                nativeAppTotal: null,
              );
          final ratio = (data.deviceTotal != null && data.deviceTotal! > 0)
              ? (data.displayedTotal / data.deviceTotal!).clamp(0.0, 1.0)
              : 0.0;
          final repo = ref.read(conversationCacheRepositoryProvider);
          final chatTotal = data.chatStats.total;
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
                title: '本机目录统计合计',
                subtitle:
                    '${_fmt(data.fileSystemTotal)}（Application Support + Documents + Temp）',
                leading: const Icon(Icons.folder_outlined),
              ),
              SettingsRow(
                title: '应用占用',
                subtitle: data.nativeAppTotal == null
                    ? '${_fmt(data.fileSystemTotal)}（系统未返回 App 总占用）'
                    : _fmt(data.nativeAppTotal!),
                leading: const Icon(Icons.sd_storage_outlined),
              ),
              SettingsRow(
                title: 'Application Support',
                subtitle:
                    '${_fmt(data.supportDirBytes)} · ${_percentOf(data.supportDirBytes, data.fileSystemTotal)}',
                leading: const Icon(Icons.folder_zip_outlined),
              ),
              SettingsRow(
                title: 'Documents',
                subtitle:
                    '${_fmt(data.docsDirBytes)} · ${_percentOf(data.docsDirBytes, data.fileSystemTotal)}',
                leading: const Icon(Icons.description_outlined),
              ),
              SettingsRow(
                title: 'Temp',
                subtitle:
                    '${_fmt(data.tempDirBytes)} · ${_percentOf(data.tempDirBytes, data.fileSystemTotal)}',
                leading: const Icon(Icons.auto_delete_outlined),
              ),
              SettingsRow(
                title: '必要文件',
                subtitle:
                    '${_fmt(data.essential)} · ${_percentOf(data.essential, data.displayedTotal)}',
                leading: const Icon(Icons.security_outlined),
              ),
              SettingsRow(
                title: '聊天数据总量',
                subtitle:
                    '${_fmt(chatTotal)} · ${_percentOf(chatTotal, data.displayedTotal)}',
                leading: const Icon(Icons.forum_outlined),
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
                  onPressed: data.updateApkBytes == 0 ? null : _clearUpdateApks,
                  child: const Text('删除'),
                ),
              ),
              if (data.updateCachePath.isNotEmpty)
                SettingsRow(
                  title: '更新包缓存目录',
                  subtitle: data.updateCachePath,
                  leading: const Icon(Icons.folder_special_outlined),
                ),
              SettingsRow(
                title: '会话列表缓存',
                subtitle:
                    '${_fmt(data.chatStats.conversationListBytes)} · ${_percentOf(data.chatStats.conversationListBytes, chatTotal)}',
                leading: const Icon(Icons.view_list_outlined),
              ),
              SettingsRow(
                title: '隐藏会话标记',
                subtitle:
                    '${_fmt(data.chatStats.hiddenConversationBytes)} · ${_percentOf(data.chatStats.hiddenConversationBytes, chatTotal)}',
                leading: const Icon(Icons.visibility_off_outlined),
              ),
              SettingsRow(
                title: '聊天附件本地缓存',
                subtitle:
                    '${_fmt(data.chatStats.attachmentBytes)} · ${_percentOf(data.chatStats.attachmentBytes, chatTotal)}',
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
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('统计说明'),
                subtitle: Text(
                  data.nativeAppTotal == null
                      ? '当前页面主要基于可遍历目录和本地缓存键做估算；系统未返回 App 总占用时，将以目录统计合计作为近似值。'
                      : '“应用占用”来自系统返回值；“本机目录统计合计”来自可遍历目录扫描，因此两者可能不完全一致。',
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
