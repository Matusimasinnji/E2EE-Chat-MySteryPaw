import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/api_settings_dialog.dart';
import '../../../core/auth/session_controller.dart';
import '../../../shared/widgets/primary_button.dart';
import '../../../shared/widgets/page_header.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_language_picker.dart';
import '../../../core/errors/app_error.dart';
import '../../onboarding/data/onboarding_repository.dart';
import '../../onboarding/presentation/onboarding_page.dart';
import '../data/auth_dtos.dart';
import '../data/auth_repository.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class LoginBackground extends StatelessWidget {
  final bool disableInteractions;

  const LoginBackground({super.key, this.disableInteractions = false});

  @override
  Widget build(BuildContext context) {
    final widget = SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: const [
                      SizedBox(height: 12),
                      SizedBox(height: 12),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return disableInteractions ? IgnorePointer(child: widget) : widget;
  }
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _onboardingChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showOnboardingIfNeeded();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _showOnboardingIfNeeded() async {
    if (_onboardingChecked) {
      return;
    }
    _onboardingChecked = true;
    final seen =
        await ref.read(onboardingRepositoryProvider).hasSeenOnboarding();
    if (!mounted || seen) {
      return;
    }
    await showOnboardingDrawerSheet(context);
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final user = await ref.read(authRepositoryProvider).login(
            LoginRequestDto(
              email: _emailController.text.trim(),
              password: _passwordController.text,
            ),
          );
      await ref.read(sessionControllerProvider.notifier).setAuthenticated(user);
      if (mounted) {
        context.go('/chats');
      }
    } on AppError catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _error = '登录失败，请检查网络或稍后重试');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _continueAsGuest() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final user = await ref.read(authRepositoryProvider).continueAsGuest();
      await ref.read(sessionControllerProvider.notifier).setAuthenticated(user);
      if (mounted) {
        context.go('/chats');
      }
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '无法创建临时身份，请检查网络或 API 地址');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background =
        isDark ? const Color(0xFF0F1115) : const Color(0xFFF3F6FA);
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: '后端 API 设置',
            onPressed: () => showApiBaseUrlDialog(context, ref),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              isDark ? const Color(0xFF171A21) : const Color(0xFFEFF5FF),
              background,
              isDark ? const Color(0xFF0B0D10) : const Color(0xFFF7F8FB),
            ],
          ),
        ),
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Icon(
                          Icons.lock_outline,
                          color: scheme.onPrimaryContainer,
                          size: 34,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const PageHeader(
                      sectionLabel: null,
                      title: '匿爪',
                      // subtitle intentionally omitted to match compact login header
                    ),
                    const SizedBox(height: 24),
                    AppCard(
                      padding: const EdgeInsets.all(22),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AppLanguageSelectorButton(fullWidth: true),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration:
                                  const InputDecoration(labelText: 'Email'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                      ? '请输入 email'
                                      : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: true,
                              decoration:
                                  const InputDecoration(labelText: 'Password'),
                              validator: (value) =>
                                  value == null || value.length < 8
                                      ? '密码至少 8 位'
                                      : null,
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                style: TextStyle(
                                    color: Theme.of(context).colorScheme.error),
                              ),
                            ],
                            const SizedBox(height: 18),
                            PrimaryButton(
                              onPressed: _loading ? null : _login,
                              loading: _loading,
                              child: const Text('登录'),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: _loading ? null : _continueAsGuest,
                              icon: const Icon(Icons.bolt_outlined),
                              label: const Text('免登录使用'),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: () => context.go('/register'),
                              child: const Text('创建新账号'),
                            ),
                          ],
                        ),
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
