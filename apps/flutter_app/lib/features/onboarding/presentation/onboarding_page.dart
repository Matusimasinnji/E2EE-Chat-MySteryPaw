import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

// session_controller not required here; onboarding only marks seen in storage.
import '../data/onboarding_repository.dart';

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
      emoji: '🛡️',
      title: '安全，从知道边界开始。',
      description1: '我们会尽力保护消息内容，\n但没有任何聊天软件能替你解决所有风险。',
      description2: '继续之前，请先了解\n这个应用能保护什么，不能保护什么。',
      primaryLabel: '继续',
      secondaryLabel: '稍后阅读',
    ),
    _OnboardingStep(
      emoji: '📱',
      title: '如果设备已经不安全，\n加密也帮不了你。',
      description1: '如果你的手机被恶意软件、远程控制、\n录屏工具或系统监控影响，\n消息可能在加密前或解密后被看到。',
      description2: '端到端加密保护传输过程，\n不能修复一台已经被控制的设备。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      emoji: '👀',
      title: '对方看到的内容，\n对方就可能保存。',
      description1: '即使消息是加密发送的，\n接收方仍然可以截图、录屏、\n复制、拍照或再次转发。',
      description2: '加密能限制旁观者，\n不能限制你正在发送给的人。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      emoji: '🌐',
      title: '内容可以加密，\n痕迹不一定会消失。',
      description1: '账号、设备、公钥、登录状态、\n消息时间或网络请求，\n仍可能留下使用线索。',
      description2: '这个应用致力于减少暴露，\n但它不是匿名网络，\n也不能隐藏一切信息。',
      primaryLabel: '继续',
      secondaryLabel: '返回',
    ),
    _OnboardingStep(
      emoji: '🧭',
      title: '请把它当作\n正在成长中的安全工具。',
      description1: '当前版本仍处于早期阶段，\n不应被视为适合高风险场景的完整方案。',
      description2: '如果你理解这些限制，\n你就能更清楚地判断：\n什么时候适合使用它。',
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
      // 完成 onboarding 后始终展示登录页（router 会根据认证状态做重定向）
      GoRouter.of(context).go('/login');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Drawer height: 调整这个乘数来改变抽屉距离屏幕顶端的间距，
    // 值越大抽屉越高、顶端间距越小（例如 0.92 表示顶部保留 8% 高度）。
    final pageHeight = MediaQuery.of(context).size.height * 0.92;
    final safeBottom = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Stack(
          children: [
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
                child: Container(
                  height: pageHeight,
                  // 将左右边距设为 0 以扩展到屏幕两侧；如需一点间隙可改为 8 或 16。
                  margin: EdgeInsets.fromLTRB(0, 0, 0, safeBottom),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(32),
                      topRight: Radius.circular(32),
                    ),
                    border: Border.all(color: const Color(0xFFE3E9F2)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x14000000),
                        blurRadius: 36,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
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
                            horizontal: 22, vertical: 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _finishOnboarding,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4F6CF7),
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: Text(_steps[_pageIndex].primaryLabel),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextButton(
                              onPressed: () {
                                if (_pageIndex == 0) {
                                  // 第一页的“稍后阅读”保持跳过并结束 onboarding
                                  _finishOnboarding(skip: true);
                                } else {
                                  // 其他页的“返回”行为是回到上一页
                                  _goToPage(_pageIndex - 1);
                                }
                              },
                              child: Text(
                                _steps[_pageIndex].secondaryLabel,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: const Color(0xFF4F6CF7),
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
          ],
        ),
      ),
    );
  }
}

class _OnboardingStep {
  final String emoji;
  final String title;
  final String description1;
  final String description2;
  final String primaryLabel;
  final String secondaryLabel;

  const _OnboardingStep({
    required this.emoji,
    required this.title,
    required this.description1,
    required this.description2,
    required this.primaryLabel,
    required this.secondaryLabel,
  });
}

// handle bar removed — kept as design revision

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
    final isFirst = pageIndex == 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(height: 18),
          Text(
            step.emoji,
            style: TextStyle(fontSize: isFirst ? 60 : 50),
          ),
          const SizedBox(height: 22),
          Text(
            step.title,
            textAlign: TextAlign.center,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1F2937),
              height: 1.2,
              // 除第一页外稍微调小标题字号
              fontSize: isFirst ? null : 20,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            step.description1,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              height: 1.7,
              color: const Color(0xFF52606D),
              fontSize: isFirst ? null : 14,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            step.description2,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              height: 1.7,
              color: const Color(0xFF52606D),
              fontSize: isFirst ? null : 14,
            ),
          ),
          const Spacer(),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
