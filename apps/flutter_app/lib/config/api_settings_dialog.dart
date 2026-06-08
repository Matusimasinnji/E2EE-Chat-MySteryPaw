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
import '../features/profile/presentation/related_document_reader.dart';
import '../i18n/app_language_controller.dart';
import '../i18n/app_strings.dart';
import 'api_base_url_controller.dart';

const _apiDrawerHeightFactor = 0.97;
const int _customApiDocumentIndex = 3;
const String _customApiDocumentSectionId = 'risk_overview';

Future<void> showApiBaseUrlDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final strings = ref.read(appStringsProvider);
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
    await _logoutAfterApiChange(context, ref, strings);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }
}

class _ApiChangeDrawerPanel extends ConsumerStatefulWidget {
  const _ApiChangeDrawerPanel({required this.initialUrl});

  final String initialUrl;

  @override
  ConsumerState<_ApiChangeDrawerPanel> createState() =>
      _ApiChangeDrawerPanelState();
}

class _ApiChangeDrawerPanelState extends ConsumerState<_ApiChangeDrawerPanel> {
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

  Future<void> _openApiDocument() {
    return openRelatedDocumentChapter(
      context,
      documentIndex: _customApiDocumentIndex,
      sectionId: _customApiDocumentSectionId,
    );
  }

  void _continueFromEdit({required bool resetToDefault}) {
    final strings = ref.read(appStringsProvider);
    final trimmed = _urlController.text.trim();
    if (!resetToDefault && trimmed.isEmpty) {
      setState(() => _urlError = strings.apiEnterUrlError);
      return;
    }
    setState(() {
      _urlError = null;
      _resetToDefault = resetToDefault;
    });
    _goToPage(2);
  }

  void _finish() {
    final strings = ref.read(appStringsProvider);
    final valid = _confirmController.text.trim() == strings.apiConfirmValue;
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
    final strings = ref.watch(appStringsProvider);
    final height = MediaQuery.sizeOf(context).height * _apiDrawerHeightFactor;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final panelColor = isDark ? Colors.black : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF1F2937);
    final bodyColor =
        isDark ? const Color(0xFFCBD5E1) : const Color(0xFF52606D);
    final confirmValid =
        _confirmController.text.trim() == strings.apiConfirmValue;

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
                          title: strings.apiChangeStep1Title,
                          body: strings.apiChangeStep1Body,
                          titleColor: titleColor,
                          bodyColor: bodyColor,
                          iconColor: titleColor,
                          child: const SizedBox.shrink(),
                        ),
                        _ApiDrawerPage(
                          iconAsset: 'assets/onboarding/screen_share.svg',
                          title: strings.apiChangeStep2Title,
                          body: strings.apiChangeStep2Body,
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
                              labelText: strings.apiUrlLabel,
                              helperText: strings.apiUrlHelper,
                              errorText: _urlError,
                            ),
                          ),
                        ),
                        _ApiDrawerPage(
                          iconAsset: 'assets/onboarding/user_shield.svg',
                          title: strings.apiChangeStep3Title,
                          body: strings.apiChangeStep3Body,
                          titleColor: titleColor,
                          bodyColor: bodyColor,
                          iconColor: titleColor,
                          child: TextField(
                            controller: _confirmController,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: strings.apiConfirmLabel,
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
                      vertical: 10,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_pageIndex == 0) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                            child: Column(
                              children: [
                                Text(
                                  '警示：自定义后端 API 可能导致登录态失效、数据不同步、附件不可用，或者把请求发送到并非官方控制的服务。',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: bodyColor,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: _openApiDocument,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 0),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('了解自定义后端 API 相关说明与边界'),
                                ),
                              ],
                            ),
                          ),
                        ],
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
                              0 => strings.apiContinue,
                              1 => strings.apiContinueConfirm,
                              _ => strings.apiConfirmChangeAndLogout,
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
                                    strings.apiCancel,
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
                                    strings.apiRestoreDefault,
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
                              _pageIndex == 0
                                  ? strings.apiCancel
                                  : strings.apiBack,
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

Future<void> _logoutAfterApiChange(
  BuildContext context,
  WidgetRef ref,
  AppStrings strings,
) async {
  final userId = ref.read(sessionControllerProvider).user?.id;
  final isAuthenticated = ref.read(sessionControllerProvider).isAuthenticated;
  var deleteLocalKeys = false;
  if (isAuthenticated && context.mounted) {
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.apiLogoutTitle),
        content: Text(strings.apiLogoutBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(strings.apiLogoutKeep),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(strings.apiLogoutDelete),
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
