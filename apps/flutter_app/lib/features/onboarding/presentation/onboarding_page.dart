import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_language_picker.dart';
import '../../../shared/widgets/primary_button.dart';
import '../data/onboarding_repository.dart';

const _onboardingDrawerHeightFactor = 0.97;

Future<void> showOnboardingDrawerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.transparent,
    builder: (context) => _OnboardingDrawerPanel(
      onClosed: () => Navigator.of(context).pop(),
    ),
  );
}

class OnboardingDrawerPage extends StatelessWidget {
  const OnboardingDrawerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: _OnboardingDrawerPanel(
        onClosed: () => context.go('/login'),
      ),
    );
  }
}

const _steps = <_OnboardingStep>[
  _OnboardingStep(
    iconAsset: 'assets/onboarding/user_shield.svg',
    title: '你的消息，只属于你们。',
    description1: '消息会在本机加密后发送。服务器只能保存密文，无法读取内容。',
    description2: '',
    primaryLabel: '继续',
    secondaryLabel: '稍后阅读',
  ),
  _OnboardingStep(
    iconAsset: 'assets/onboarding/device_mobile_question.svg',
    title: '请备份你的密钥。',
    description1: '换手机、重装 App 或清除数据后，你需要密钥备份才能恢复旧消息。备份密码无法找回。',
    description2: '',
    primaryLabel: '继续',
    secondaryLabel: '返回',
  ),
  _OnboardingStep(
    iconAsset: 'assets/onboarding/screen_share.svg',
    title: '安全也有边界。',
    description1: '如果设备已被控制，或对方截图、录屏、转发，任何聊天软件都无法完全阻止。请根据场景谨慎使用。',
    description2: '',
    primaryLabel: '我已了解，继续使用',
    secondaryLabel: '返回',
  ),
];

class _OnboardingDrawerPanel extends ConsumerStatefulWidget {
  const _OnboardingDrawerPanel({required this.onClosed});

  final VoidCallback onClosed;

  @override
  ConsumerState<_OnboardingDrawerPanel> createState() =>
      _OnboardingDrawerPanelState();
}

class _OnboardingDrawerPanelState
    extends ConsumerState<_OnboardingDrawerPanel> {
  final _pageController = PageController();
  int _pageIndex = 0;
  bool _isClosing = false;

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
    Future<void>.delayed(const Duration(milliseconds: 360), () {
      if (!mounted) {
        return;
      }
      widget.onClosed();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final height =
        MediaQuery.sizeOf(context).height * _onboardingDrawerHeightFactor;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    return SafeArea(
      top: false,
      bottom: false,
      child: AnimatedSlide(
        offset: Offset(
          0,
          _isClosing ? 1.2 : 0,
        ),
        duration: const Duration(milliseconds: 420),
        curve: _isClosing ? Curves.easeInBack : Curves.easeOutCubic,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding:
                isIOS ? EdgeInsets.zero : EdgeInsets.only(bottom: safeBottom),
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: AppCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: AppLanguageSelectorButton(compact: true),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: _steps.length,
                        physics: const BouncingScrollPhysics(),
                        onPageChanged: (index) =>
                            setState(() => _pageIndex = index),
                        itemBuilder: (context, index) => _OnboardingCardContent(
                          step: _steps[index],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                        _steps.length,
                        (index) => Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: index == _pageIndex
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outlineVariant,
                          ),
                        ),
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
      ),
    );
  }
}

class _OnboardingStep {
  const _OnboardingStep({
    required this.iconAsset,
    required this.title,
    required this.description1,
    required this.description2,
    required this.primaryLabel,
    required this.secondaryLabel,
  });

  final String iconAsset;
  final String title;
  final String description1;
  final String description2;
  final String primaryLabel;
  final String secondaryLabel;
}

class _OnboardingCardContent extends StatelessWidget {
  const _OnboardingCardContent({
    required this.step,
  });

  final _OnboardingStep step;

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
          SvgPicture.asset(
            step.iconAsset,
            width: 64,
            height: 64,
            color: const Color(0xFF1F2937),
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
