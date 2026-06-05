import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../profile/presentation/related_document_reader.dart';
import '../../../i18n/app_language_controller.dart';

const int _onboardingDisclaimerDocumentIndex = 0;
const String _onboardingDisclaimerSectionId = 'regional_scope';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  static const _seenKey = 'onboarding.seen.v1';
  static const _drawerHeightFactor = 0.97;

  final _controller = PageController();
  var _index = 0;
  var _checking = true;

  @override
  void initState() {
    super.initState();
    _skipIfSeen();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _skipIfSeen() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool(_seenKey) ?? false;
    if (!mounted) return;
    if (seen) {
      context.go('/login');
      return;
    }
    setState(() => _checking = false);
  }

  Future<void> _finish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seenKey, true);
    if (mounted) context.go('/login');
  }

  void _next(int itemCount) {
    if (_index == itemCount - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _openDisclaimer() {
    return openRelatedDocumentChapter(
      context,
      documentIndex: _onboardingDisclaimerDocumentIndex,
      sectionId: _onboardingDisclaimerSectionId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final items = <_OnboardingItem>[
      _OnboardingItem(
        title: strings.onboardingTitle1,
        body: strings.onboardingBody1,
        asset: 'assets/onboarding/user_shield.svg',
      ),
      _OnboardingItem(
        title: strings.onboardingTitle2,
        body: strings.onboardingBody2,
        asset: 'assets/onboarding/device_mobile_question.svg',
      ),
      _OnboardingItem(
        title: strings.onboardingTitle3,
        body: strings.onboardingBody3,
        asset: 'assets/onboarding/world_x.svg',
      ),
    ];

    if (_checking) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * _drawerHeightFactor,
            width: double.infinity,
            child: Card(
              margin: EdgeInsets.zero,
              color: Theme.of(context).colorScheme.surface,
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
                      itemCount: items.length,
                      onPageChanged: (value) => setState(() => _index = value),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            children: [
                              const SizedBox(height: 24),
                              SvgPicture.asset(
                                item.asset,
                                height: 180,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                              const SizedBox(height: 36),
                              Text(
                                item.title,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      fontWeight: FontWeight.w800,
                                      height: 1.18,
                                      fontSize: 28,
                                    ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                item.body,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      height: 1.7,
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
                        if (_index == items.length - 1) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                            child: Column(
                              children: [
                                Text(
                                  '警示：本项目按现状提供，功能、可用性与支持范围都可能随版本变化，请在确认理解边界后再开始使用。',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontSize: 12,
                                        height: 1.5,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: _openDisclaimer,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(0, 0),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    '使用即表示你已阅读并同意《免责声明与服务边界》',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        FilledButton(
                          onPressed: () => _next(items.length),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: Text(
                            _index == items.length - 1
                                ? strings.onboardingStart
                                : strings.apiContinue,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _index == 0
                              ? null
                              : () => _controller.previousPage(
                                    duration:
                                        const Duration(milliseconds: 220),
                                    curve: Curves.easeOut,
                                  ),
                          child: Text(
                            '返回上一页',
                            style: Theme.of(context)
                                .textTheme
                                .bodyLarge
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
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

class _OnboardingItem {
  const _OnboardingItem({
    required this.title,
    required this.body,
    required this.asset,
  });

  final String title;
  final String body;
  final String asset;
}
