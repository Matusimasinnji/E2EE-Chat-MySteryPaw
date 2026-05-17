import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/foundation.dart';

import '../data/onboarding_repository.dart';
import '../../auth/presentation/login_page.dart';
import '../../../shared/widgets/primary_button.dart';
import '../../../shared/widgets/app_card.dart';
import 'package:flutter_svg/flutter_svg.dart';

class OnboardingDrawerPage extends ConsumerStatefulWidget {
  const OnboardingDrawerPage({super.key});

  @override
  ConsumerState<OnboardingDrawerPage> createState() =>
      _OnboardingDrawerPageState();
}

class _OnboardingDrawerPageState extends ConsumerState<OnboardingDrawerPage> {
  final _pageController = PageController();
  int _pageIndex = 0;
  bool _isClosing = false;
  bool _isVisible = false;

  static const _steps = <_OnboardingStep>[
    _OnboardingStep(
      iconAsset: 'assets/onboarding/user_shield.svg',
      title: '安全，从知道边界开始。',
      description1: '我们会尽力保护消息内容，\n但没有任何聊天软件能替你解决所有风险。',
      description2: '继续之前，请先了解\n这个应用能保护什么，不能保护什么。',
      primaryLabel: '继续',
      secondaryLabel: '稍后阅读',
    ),
    _OnboardingStep(
      iconAsset: 'assets/onboarding/device_mobile_question.svg',
      title: '如果设备已经不安全，\n匿爪也帮不了你。',
      description1: '如果你的设备被恶意软件、远程控制、\n录屏工具或系统监控影响，\n消息可能在加密前或解密后被看到。',
      description2: '端到端加密保护传输过程，\n无法保护一台已经被污染的设备。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      iconAsset: 'assets/onboarding/screen_share.svg',
      title: '对方看到的内容，\n对方就可能保存。',
      description1: '即使消息是加密发送的，\n接收方仍然可以截图、录屏、\n复制、拍照或再次转发。',
      description2: '加密能限制旁观者，\n不能限制你正在发送给的人。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      iconAsset: 'assets/onboarding/world_x.svg',
      title: '内容可以加密，\n痕迹不一定会消失。',
      description1: '账号、设备、公钥、登录状态、\n消息时间或网络请求，\n仍可能留下使用线索。',
      description2: '匿爪致力于减少暴露，\n但它不是匿名网络，\n也不能隐藏一切信息。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      iconAsset: 'assets/onboarding/brand_safari.svg',
      title: '这不是完整的安全解决方案。',
      description1: '匿爪还在早期阶段，\n有些功能和安全设计仍在完善。\n它可以帮助减少风险，\n但不能覆盖所有情况。',
      description2: '在更敏感的场景中，\n请不要只依赖一个工具来保障安全。',
      primaryLabel: '我已了解，继续使用',
      secondaryLabel: '返回',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() => _isVisible = true);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _finishOnboarding({bool skip = false}) async {
    if (!skip && _pageIndex != _steps.length - 1) {
      _goToPage(_pageIndex + 1);
      return;
    }

    await ref.read(onboardingRepositoryProvider).markOnboardingSeen();
    _closeSheet();
  }

  void _closeSheet() {
    setState(() => _isClosing = true);
    Future<void>.delayed(const Duration(milliseconds: 520), () {
      if (!mounted) return;
      GoRouter.of(context).go('/login');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 仅在 iOS 上调整：顶部下移（卡片更低）并去掉底部 safe area 额外内边距
    final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final pageHeight = isIOS
        ? MediaQuery.of(context).size.height * 0.92
        : MediaQuery.of(context).size.height * 0.94;
    final safeBottom = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Stack(
          children: [
            const Positioned.fill(
                child: LoginBackground(disableInteractions: true)),
            AnimatedSlide(
              offset: Offset(
                  0,
                  _isClosing
                      ? 1.2
                      : _isVisible
                          ? 0
                          : 1),
              duration: const Duration(milliseconds: 520),
              curve: _isClosing ? Curves.easeInBack : Curves.easeOutCubic,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  // iOS 去掉底部 safe area 的额外内边距，让卡片可以覆盖到底部；其他平台保留 safeBottom
                  padding: isIOS
                      ? EdgeInsets.zero
                      : EdgeInsets.fromLTRB(0, 0, 0, safeBottom),
                  child: SizedBox(
                    height: pageHeight,
                    width: double.infinity,
                    child: AppCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(28),
                        topRight: Radius.circular(28),
                      ),
                      child: Column(
                        children: [
                          const SizedBox(height: 6),
                          Expanded(
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: _steps.length,
                              physics: const NeverScrollableScrollPhysics(),
                              onPageChanged: (index) =>
                                  setState(() => _pageIndex = index),
                              itemBuilder: (context, index) =>
                                  _OnboardingCardContent(
                                step: _steps[index],
                                pageIndex: index,
                                totalPages: _steps.length,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PrimaryButton(
                                  onPressed: _finishOnboarding,
                                  loading: false,
                                  child: Text(_steps[_pageIndex].primaryLabel),
                                ),
                                const SizedBox(height: 10),
                                TextButton(
                                  onPressed: () {
                                    if (_pageIndex == 0) {
                                      _finishOnboarding(skip: true);
                                    } else {
                                      _goToPage(_pageIndex - 1);
                                    }
                                  },
                                  child: Text(
                                    _steps[_pageIndex].secondaryLabel,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color:
                                          Theme.of(context).colorScheme.primary,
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
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingStep {
  final String iconAsset;
  final String title;
  final String description1;
  final String description2;
  final String primaryLabel;
  final String secondaryLabel;

  const _OnboardingStep({
    required this.iconAsset,
    required this.title,
    required this.description1,
    required this.description2,
    required this.primaryLabel,
    required this.secondaryLabel,
  });
}

class _OnboardingCardContent extends StatelessWidget {
  const _OnboardingCardContent({
    required this.step,
    required this.pageIndex,
    required this.totalPages,
  });

  final _OnboardingStep step;
  final int pageIndex;
  final int totalPages;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(height: isIOS ? 32 : 18),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.9, end: 1.0),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) => Transform.scale(
              scale: scale,
              child: child,
            ),
            child: SvgPicture.asset(
              step.iconAsset,
              width: 64,
              height: 64,
              color: const Color(0xFF1F2937),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1F2937),
              height: 1.18,
              fontSize: 28,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            step.description1,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              height: 1.7,
              color: const Color(0xFF52606D),
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            step.description2,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              height: 1.7,
              color: const Color(0xFF52606D),
              fontSize: 16,
            ),
          ),
          const Spacer(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
