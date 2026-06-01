import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session_controller.dart';
import '../core/network/dio_factory.dart';
import '../core/sync/message_sync_controller.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/conversations/data/conversation_cache_repository.dart';
import '../features/keys/data/device_key_repository.dart';
import 'api_base_url_controller.dart';

const _apiConfirmText = '我确认修改API';
const _apiDrawerHeightFactor = 0.97;

Future<void> showApiBaseUrlDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final draft = await showModalBottomSheet<_ApiChangeDraft>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _ApiChangeDrawerPanel(
      initialUrl: ref.read(apiBaseUrlControllerProvider),
    ),
  );
  if (draft == null || !context.mounted) return;

  try {
    if (draft.resetToDefault) {
      await ref.read(apiBaseUrlControllerProvider.notifier).reset();
    } else {
      await ref
          .read(apiBaseUrlControllerProvider.notifier)
          .setBaseUrl(draft.url);
    }
    if (!context.mounted) return;
    await _logoutAfterApiChange(context, ref);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }
}

class _ApiChangeDrawerPanel extends StatefulWidget {
  const _ApiChangeDrawerPanel({required this.initialUrl});

  final String initialUrl;

  @override
  State<_ApiChangeDrawerPanel> createState() => _ApiChangeDrawerPanelState();
}

class _ApiChangeDrawerPanelState extends State<_ApiChangeDrawerPanel> {
  final _pageController = PageController();
  final _urlController = TextEditingController();
  final _confirmController = TextEditingController();
  int _pageIndex = 0;
  bool _resetToDefault = false;
  String? _urlError;

  @override
  void initState() {
    super.initState();
    _urlController.text = widget.initialUrl;
  }

  @override
  void dispose() {
    _pageController.dispose();
    _urlController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _continueFromEdit({required bool resetToDefault}) {
    final trimmed = _urlController.text.trim();
    if (!resetToDefault && trimmed.isEmpty) {
      setState(() => _urlError = '请输入新的 API 地址');
      return;
    }
    setState(() {
      _urlError = null;
      _resetToDefault = resetToDefault;
    });
    _goToPage(2);
  }

  void _finish() {
    final valid = _confirmController.text.trim() == _apiConfirmText;
    if (!valid) return;
    Navigator.of(context).pop(
      _ApiChangeDraft(
        url: _urlController.text.trim(),
        resetToDefault: _resetToDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * _apiDrawerHeightFactor;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final panelColor = isDark ? Colors.black : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF1F2937);
    final bodyColor =
        isDark ? const Color(0xFFCBD5E1) : const Color(0xFF52606D);
    final confirmValid = _confirmController.text.trim() == _apiConfirmText;

    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Card(
              margin: EdgeInsets.zero,
              color: panelColor,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
                side: BorderSide.none,
              ),
              child: Column(
                children: [
                  const SizedBox(height: 6),
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (index) =>
                          setState(() => _pageIndex = index),
                      children: [
                        _ApiDrawerPage(
                          iconAsset: 'assets/onboarding/world_x.svg',
                          title: '修改后端 API',
                          body:
                              '非官方 API 可能记录你的登录状态、设备公钥、联络查询和网络请求元数据。它不能直接读取端到端加密消息明文，但仍可能影响账号与同步结果。\n\n这是你自己的选择，请只在确认信任新服务端时继续。',
                          titleColor: titleColor,
                          bodyColor: bodyColor,
                          iconColor: titleColor,
                          child: const SizedBox.shrink(),
                        ),
                        _ApiDrawerPage(
                          iconAsset: 'assets/onboarding/screen_share.svg',
                          title: '输入新的 API 地址',
                          body: '修改后会退出当前登录。你可以恢复默认地址，也可以输入你确认可信的 HTTPS API。',
                          titleColor: titleColor,
                          bodyColor: bodyColor,
                          iconColor: titleColor,
                          child: TextField(
                            controller: _urlController,
                            keyboardType: TextInputType.url,
                            onChanged: (_) {
                              if (_urlError != null) {
                                setState(() => _urlError = null);
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'API URL',
                              helperText:
                                  '例如：https://api.mysterypawapi.dpdns.org',
                              errorText: _urlError,
                            ),
                          ),
                        ),
                        _ApiDrawerPage(
                          iconAsset: 'assets/onboarding/user_shield.svg',
                          title: '最后确认',
                          body: '修改 API 后，当前设备会退出登录。请输入“$_apiConfirmText”继续。',
                          titleColor: titleColor,
                          bodyColor: bodyColor,
                          iconColor: titleColor,
                          child: TextField(
                            controller: _confirmController,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: '确认文本',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 16,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton(
                          onPressed: switch (_pageIndex) {
                            0 => () => _goToPage(1),
                            1 => () => _continueFromEdit(resetToDefault: false),
                            _ => confirmValid ? _finish : null,
                          },
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: Text(
                            switch (_pageIndex) {
                              0 => '继续',
                              1 => '继续确认',
                              _ => '确认修改并退出登录',
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_pageIndex == 1)
                          Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  onPressed: () => Navigator.of(context).pop(),
                                  child: Text(
                                    '取消',
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: TextButton(
                                  onPressed: () =>
                                      _continueFromEdit(resetToDefault: true),
                                  child: Text(
                                    '恢复官方默认 API',
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          TextButton(
                            onPressed: () {
                              if (_pageIndex == 0) {
                                Navigator.of(context).pop();
                              } else {
                                _goToPage(_pageIndex - 1);
                              }
                            },
                            child: Text(
                              _pageIndex == 0 ? '取消' : '返回上一页',
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ApiDrawerPage extends StatelessWidget {
  const _ApiDrawerPage({
    required this.iconAsset,
    required this.title,
    required this.body,
    required this.titleColor,
    required this.bodyColor,
    required this.iconColor,
    required this.child,
  });

  final String iconAsset;
  final String title;
  final String body;
  final Color titleColor;
  final Color bodyColor;
  final Color iconColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 24),
          SvgPicture.asset(
            iconAsset,
            width: 64,
            height: 64,
            color: iconColor,
          ),
          const SizedBox(height: 22),
          Text(
            title,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: titleColor,
              height: 1.18,
              fontSize: 28,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            body,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              height: 1.7,
              color: bodyColor,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 20),
          child,
          const Spacer(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

Future<void> _logoutAfterApiChange(BuildContext context, WidgetRef ref) async {
  final userId = ref.read(sessionControllerProvider).user?.id;
  final isAuthenticated = ref.read(sessionControllerProvider).isAuthenticated;
  var deleteLocalKeys = false;
  if (isAuthenticated && context.mounted) {
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text(
          '是否同时删除本地缓存记录和本地设备密钥？不删除时，本地密钥会保留在此设备。',
        ),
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
    if (choice == null) return;
    deleteLocalKeys = choice;
  }

  try {
    if (isAuthenticated) {
      await ref.read(authRepositoryProvider).logout();
    }
  } catch (_) {
    // The API was intentionally changed; local logout must still complete.
  } finally {
    await ref.read(sessionCookieStoreProvider).clear();
    ref.read(messageSyncControllerProvider.notifier).stop();
    if (userId != null) {
      await ref.read(conversationCacheRepositoryProvider).clearAll(userId);
    }
    if (deleteLocalKeys) {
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

class _ApiChangeDraft {
  const _ApiChangeDraft({
    required this.url,
    this.resetToDefault = false,
  });

  final String url;
  final bool resetToDefault;
}
