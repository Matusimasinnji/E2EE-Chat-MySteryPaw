import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/app_lock_controller.dart';
import '../../../core/security/app_lock_overlay.dart';
import '../../settings/presentation/widgets/settings_group.dart';

class AppLockPage extends ConsumerStatefulWidget {
  const AppLockPage({super.key});

  @override
  ConsumerState<AppLockPage> createState() => _AppLockPageState();
}

class _AppLockPageState extends ConsumerState<AppLockPage> {
  final _idleSecondsController = TextEditingController(text: '60');
  final _failureThresholdController = TextEditingController(text: '10');

  bool _biometricEnabled = false;
  bool _wipeEnabled = false;
  bool _crisisPasswordEnabled = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
          ref.read(appLockControllerProvider.notifier).refreshBiometrics());
      _syncFromState(ref.read(appLockControllerProvider).settings);
    });
  }

  @override
  void dispose() {
    _idleSecondsController.dispose();
    _failureThresholdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appLockControllerProvider);
    final settings = state.settings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
      appBar: AppBar(title: const Text('应用锁')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsGroup(
            title: '',
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline),
                title: const Text('应用锁'),
                subtitle: Text(settings.enabled ? '已开启' : '未开启'),
                value: settings.enabled,
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value) {
                          unawaited(_enableFlow());
                        } else {
                          unawaited(_disable());
                        }
                      },
              ),
            ],
          ),
          if (settings.enabled) ...[
            SettingsGroup(
              title: '',
              children: [
                SettingsRow(
                  title: '锁定倒计时',
                  subtitle: _timeoutText(
                    int.tryParse(_idleSecondsController.text) ??
                        settings.idleTimeoutSeconds,
                  ),
                  leading: const Icon(Icons.timer_outlined),
                  onTap: () => _chooseTimeout(context),
                ),
                SettingsRow(
                  title: '解锁凭据',
                  subtitle: _typeText(settings.credentialType),
                  leading: const Icon(Icons.password_outlined),
                  trailing: const Text('修改密码'),
                  onTap: _saving ? null : () => unawaited(_changeCredential()),
                ),
              ],
            ),
            SettingsGroup(
              title: '生物识别',
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint),
                  title: const Text('允许面容 / 指纹解锁'),
                  subtitle: Text(
                    state.biometricsAvailable
                        ? '可用：${state.availableBiometrics.join('、')}'
                        : '当前设备未报告可用的生物识别能力',
                  ),
                  value: _biometricEnabled && state.biometricsAvailable,
                  onChanged: state.biometricsAvailable
                      ? (value) => unawaited(_updateSettings(
                            settings.copyWith(biometricEnabled: value),
                          ))
                      : null,
                ),
                SettingsRow(
                  title: '测试生物识别',
                  subtitle: '调用系统面容 ID / 指纹 ID，不改变应用锁设置',
                  leading: const Icon(Icons.fingerprint),
                  onTap: () => unawaited(_testBiometric()),
                ),
                SettingsRow(
                  title: '重新检测生物识别',
                  subtitle: '设备支持时才可开启',
                  leading: const Icon(Icons.sensors_outlined),
                  onTap: () => unawaited(
                    ref
                        .read(appLockControllerProvider.notifier)
                        .refreshBiometrics(),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '危机密码',
              destructive: _crisisPasswordEnabled,
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.emergency_outlined),
                  title: const Text('启用危机密码'),
                  subtitle: const Text('锁屏页输入后会删除设备密钥、本地聊天记录并退出登录'),
                  value: _crisisPasswordEnabled,
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value) {
                            unawaited(_setCrisisPassword());
                          } else {
                            unawaited(_clearCrisisPassword());
                          }
                        },
                ),
                if (_crisisPasswordEnabled)
                  SettingsRow(
                    title: '修改危机密码',
                    subtitle: '必须使用当前解锁方式，避免锁屏页无法输入',
                    leading: const Icon(Icons.password_outlined),
                    onTap:
                        _saving ? null : () => unawaited(_setCrisisPassword()),
                  ),
              ],
            ),
            SettingsGroup(
              title: '失败保护',
              destructive: _wipeEnabled,
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.delete_forever_outlined),
                  title: const Text('密码错误后销毁本机数据'),
                  subtitle: const Text('仅密码 / PIN / 图案错误计数，生物识别失败不计入'),
                  value: _wipeEnabled,
                  onChanged: (value) {
                    setState(() => _wipeEnabled = value);
                    unawaited(_updateSettings(
                      settings.copyWith(wipeOnFailuresEnabled: value),
                    ));
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    controller: _failureThresholdController,
                    enabled: _wipeEnabled,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: '错误阈值',
                      helperText: '最低 1 次，无上限',
                      prefixIcon: Icon(Icons.format_list_numbered),
                    ),
                    onSubmitted: (_) => unawaited(_saveFailureThreshold()),
                  ),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  void _syncFromState(AppLockSettings settings) {
    if (!mounted) return;
    setState(() {
      _idleSecondsController.text = settings.idleTimeoutSeconds.toString();
      _failureThresholdController.text = settings.failureThreshold.toString();
      _biometricEnabled = settings.biometricEnabled;
      _wipeEnabled = settings.wipeOnFailuresEnabled;
      _crisisPasswordEnabled = settings.crisisPasswordEnabled;
      _error = null;
    });
  }

  Future<void> _enableFlow() async {
    final draft = await _showCredentialSheet(
      initialType: AppLockCredentialType.fourDigitPin,
      initialCustomPinLength: 4,
    );
    if (draft == null) return;
    var biometricEnabled = false;
    final state = ref.read(appLockControllerProvider);
    if (state.biometricsAvailable && mounted) {
      biometricEnabled = await _askEnableBiometrics(state.availableBiometrics);
    }
    await _enableWithDraft(draft, biometricEnabled: biometricEnabled);
  }

  Future<void> _changeCredential() async {
    final settings = ref.read(appLockControllerProvider).settings;
    final draft = await _showCredentialSheet(
      initialType: settings.credentialType,
      initialCustomPinLength: settings.customPinLength,
    );
    if (draft == null) return;
    await _enableWithDraft(draft, biometricEnabled: settings.biometricEnabled);
  }

  Future<_CredentialDraft?> _showCredentialSheet({
    required AppLockCredentialType initialType,
    required int initialCustomPinLength,
    String title = '设置解锁凭据',
    bool lockType = false,
  }) {
    return showModalBottomSheet<_CredentialDraft>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      showDragHandle: true,
      builder: (context) => _CredentialSetupSheet(
        title: title,
        initialType: initialType,
        initialCustomPinLength: initialCustomPinLength,
        lockType: lockType,
      ),
    );
  }

  Future<bool> _askEnableBiometrics(List<String> biometrics) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('开启生物识别解锁？'),
            content: Text('检测到可用方式：${biometrics.join('、')}。是否同时开启面容 / 指纹解锁？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('暂不开启'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('开启'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _enableWithDraft(
    _CredentialDraft draft, {
    required bool biometricEnabled,
  }) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(appLockControllerProvider.notifier).enable(
            credentialType: draft.type,
            secret: draft.secret,
            customPinLength: draft.customPinLength,
            idleTimeoutSeconds: int.tryParse(_idleSecondsController.text) ?? 60,
            biometricEnabled: biometricEnabled,
            wipeOnFailuresEnabled: _wipeEnabled,
            failureThreshold: _failureThresholdValue(),
          );
      _syncFromState(ref.read(appLockControllerProvider).settings);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('应用锁设置已保存')),
        );
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateSettings(AppLockSettings settings) async {
    await ref.read(appLockControllerProvider.notifier).updateSettings(settings);
    _syncFromState(ref.read(appLockControllerProvider).settings);
  }

  Future<void> _setCrisisPassword() async {
    final settings = ref.read(appLockControllerProvider).settings;
    final confirmed = await _confirmCrisisPasswordRisk();
    if (!confirmed) return;
    final draft = await _showCredentialSheet(
      title: '设置危机密码',
      initialType: settings.credentialType,
      initialCustomPinLength: settings.customPinLength,
      lockType: true,
    );
    if (draft == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(appLockControllerProvider.notifier).setCrisisPassword(
            secret: draft.secret,
          );
      _syncFromState(ref.read(appLockControllerProvider).settings);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('危机密码已开启')),
        );
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearCrisisPassword() async {
    await ref.read(appLockControllerProvider.notifier).clearCrisisPassword();
    _syncFromState(ref.read(appLockControllerProvider).settings);
  }

  Future<bool> _confirmCrisisPasswordRisk() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('开启危机密码？'),
            content: const Text(
              '在应用锁页面输入危机密码会立即删除本机设备密钥、清空本地聊天记录并退出登录。这个操作无法从本机撤销。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('继续设置'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _saveFailureThreshold() async {
    final settings = ref.read(appLockControllerProvider).settings;
    await _updateSettings(
      settings.copyWith(
        failureThreshold: _failureThresholdValue(),
      ),
    );
  }

  int _failureThresholdValue() {
    return max(1, int.tryParse(_failureThresholdController.text) ?? 10);
  }

  Future<void> _testBiometric() async {
    final controller = ref.read(appLockControllerProvider.notifier);
    await controller.refreshBiometrics();
    final state = ref.read(appLockControllerProvider);
    if (!mounted) return;
    if (!state.biometricsAvailable) {
      await _showResult(
        title: '测试生物识别',
        success: false,
        message: '当前设备没有可用生物识别',
        detail: '请确认设备支持面容 ID、指纹 ID，并已在系统设置中录入。',
      );
      return;
    }
    final ok = await ref
        .read(biometricAuthServiceProvider)
        .authenticate(reason: '用于测试应用锁生物识别是否可用');
    if (!mounted) return;
    await _showResult(
      title: '测试生物识别',
      success: ok,
      message: ok ? '生物识别验证成功' : '生物识别验证失败',
      detail: '可用方式：${state.availableBiometrics.join('、')}',
    );
  }

  Future<void> _showResult({
    required String title,
    required bool success,
    required String message,
    String? detail,
  }) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  success ? Icons.check_circle_outline : Icons.error_outline,
                  color: success
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
              ],
            ),
            if (detail != null && detail.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(detail),
            ],
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _disable() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('关闭应用锁'),
            content: const Text('关闭后，进入应用不再要求本机应用锁密码。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('关闭'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    await ref.read(appLockControllerProvider.notifier).disable();
    _syncFromState(AppLockSettings.disabled);
  }

  Future<void> _chooseTimeout(BuildContext context) async {
    final next = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final seconds in const [15, 30, 60, 300, 900, 1800])
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(_timeoutText(seconds)),
                onTap: () => Navigator.of(context).pop(seconds),
              ),
          ],
        ),
      ),
    );
    if (next == null) return;
    setState(() => _idleSecondsController.text = next.toString());
    final current = ref.read(appLockControllerProvider).settings;
    if (current.enabled) {
      await _updateSettings(current.copyWith(idleTimeoutSeconds: next));
    }
  }

  String _typeText(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin => '4 位纯数字 PIN',
      AppLockCredentialType.sixDigitPin => '6 位纯数字 PIN',
      AppLockCredentialType.customDigitPin => '自定义位数数字 PIN',
      AppLockCredentialType.pattern => '图案 PIN',
      AppLockCredentialType.password => '字母数字符号混合密码',
    };
  }

  String _timeoutText(int seconds) {
    if (seconds < 60) return '$seconds 秒无操作后锁定';
    if (seconds < 3600) return '${seconds ~/ 60} 分钟无操作后锁定';
    return '${seconds ~/ 3600} 小时无操作后锁定';
  }
}

class _CredentialDraft {
  const _CredentialDraft({
    required this.type,
    required this.secret,
    required this.customPinLength,
  });

  final AppLockCredentialType type;
  final String secret;
  final int customPinLength;
}

class _CredentialSetupSheet extends StatefulWidget {
  const _CredentialSetupSheet({
    required this.title,
    required this.initialType,
    required this.initialCustomPinLength,
    required this.lockType,
  });

  final String title;
  final AppLockCredentialType initialType;
  final int initialCustomPinLength;
  final bool lockType;

  @override
  State<_CredentialSetupSheet> createState() => _CredentialSetupSheetState();
}

class _CredentialSetupSheetState extends State<_CredentialSetupSheet> {
  late AppLockCredentialType _type = widget.initialType;
  late int _customPinLength = widget.initialCustomPinLength.clamp(4, 32);
  final _secretController = TextEditingController();
  final _confirmController = TextEditingController();
  final _customLengthController = TextEditingController();
  final _pattern = <int>[];
  final _confirmPattern = <int>[];
  bool _confirmingPin = false;
  bool _confirmingPattern = false;
  bool _dirty = false;
  String? _error;

  bool get _isPin =>
      _type == AppLockCredentialType.fourDigitPin ||
      _type == AppLockCredentialType.sixDigitPin ||
      _type == AppLockCredentialType.customDigitPin;

  int get _pinLength => switch (_type) {
        AppLockCredentialType.fourDigitPin => 4,
        AppLockCredentialType.sixDigitPin => 6,
        AppLockCredentialType.customDigitPin => _customPinLength,
        _ => 0,
      };

  @override
  void initState() {
    super.initState();
    _customLengthController.text = _customPinLength.toString();
  }

  @override
  void dispose() {
    _secretController.dispose();
    _confirmController.dispose();
    _customLengthController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        unawaited(_requestClose());
      },
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                SettingsGroup(
                  title: '',
                  children: [
                    if (widget.lockType)
                      SettingsRow(
                        title: '输入方式',
                        subtitle: _typeText(_type),
                        leading: const Icon(Icons.password_outlined),
                      )
                    else
                      SettingsRow(
                        title: '解锁方式',
                        subtitle: _typeText(_type),
                        leading: const Icon(Icons.password_outlined),
                        onTap: _chooseType,
                      ),
                    if (_type == AppLockCredentialType.customDigitPin)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: TextField(
                          controller: _customLengthController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: '自定义 PIN 位数',
                            prefixIcon: Icon(Icons.pin_outlined),
                          ),
                          onChanged: (value) {
                            final next =
                                (int.tryParse(value) ?? 4).clamp(4, 32);
                            setState(() {
                              _customPinLength = next;
                              _secretController.clear();
                              _confirmController.clear();
                              _confirmingPin = false;
                              _dirty = true;
                            });
                          },
                        ),
                      ),
                  ],
                ),
                if (_type == AppLockCredentialType.pattern)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _confirmingPattern ? '再次绘制图案 PIN' : '绘制图案 PIN',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        PatternPad(
                          selected:
                              _confirmingPattern ? _confirmPattern : _pattern,
                          onChanged: (next) {
                            setState(() {
                              final target = _confirmingPattern
                                  ? _confirmPattern
                                  : _pattern;
                              target
                                ..clear()
                                ..addAll(next);
                              _dirty = true;
                              _error = null;
                            });
                          },
                        ),
                        const SizedBox(height: 8),
                        if (!_confirmingPattern)
                          FilledButton.tonal(
                            onPressed: _pattern.length < 4
                                ? null
                                : () => setState(() {
                                      _confirmingPattern = true;
                                      _confirmPattern.clear();
                                      _error = null;
                                    }),
                            child: const Text('下一步，再次绘制'),
                          )
                        else
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _confirmingPattern = false;
                              _pattern.clear();
                              _confirmPattern.clear();
                              _error = null;
                            }),
                            child: const Text('重新绘制第一次'),
                          ),
                      ],
                    ),
                  )
                else if (_isPin) ...[
                  const SizedBox(height: 8),
                  Text(
                    _confirmingPin ? '再次输入 PIN' : '输入 PIN',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  _CredentialPinDots(
                    expectedLength: _pinLength,
                    currentLength: (_confirmingPin
                            ? _confirmController
                            : _secretController)
                        .text
                        .length,
                  ),
                  const SizedBox(height: 12),
                  _CredentialPinPad(
                    onDigit: _appendDigit,
                    onBackspace: _backspaceDigit,
                    onClear: _clearDigits,
                  ),
                ] else ...[
                  TextField(
                    controller: _secretController,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: const InputDecoration(
                      labelText: '输入字母数字符号混合密码',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                    onChanged: (_) {
                      setState(() {
                        _dirty = true;
                        _error = null;
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _confirmController,
                    obscureText: true,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: const InputDecoration(
                      labelText: '确认解锁凭据',
                      prefixIcon: Icon(Icons.verified_user_outlined),
                    ),
                    onChanged: (_) {
                      setState(() {
                        _dirty = true;
                        _error = null;
                      });
                    },
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _requestClose,
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _save,
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _appendDigit(String digit) {
    final target = _confirmingPin ? _confirmController : _secretController;
    if (target.text.length >= _pinLength) return;
    setState(() {
      target.text = '${target.text}$digit';
      if (!_confirmingPin && target.text.length == _pinLength) {
        _confirmingPin = true;
        _confirmController.clear();
      }
      _dirty = true;
      _error = null;
    });
  }

  void _backspaceDigit() {
    final target = _confirmingPin ? _confirmController : _secretController;
    if (target.text.isEmpty) {
      if (_confirmingPin) {
        setState(() {
          _confirmingPin = false;
          _error = null;
        });
      }
      return;
    }
    setState(() {
      target.text = target.text.substring(0, target.text.length - 1);
      _dirty = true;
      _error = null;
    });
  }

  void _clearDigits() {
    final target = _confirmingPin ? _confirmController : _secretController;
    if (target.text.isEmpty && !_confirmingPin) return;
    setState(() {
      target.clear();
      if (_confirmingPin && _confirmController.text.isEmpty) {
        _confirmingPin = false;
      }
      _dirty = true;
      _error = null;
    });
  }

  Future<void> _chooseType() async {
    final next = await showModalBottomSheet<AppLockCredentialType>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final type in AppLockCredentialType.values)
              ListTile(
                leading: Icon(_typeIcon(type)),
                title: Text(_typeText(type)),
                onTap: () => Navigator.of(context).pop(type),
              ),
          ],
        ),
      ),
    );
    if (next == null) return;
    setState(() {
      _type = next;
      _secretController.clear();
      _confirmController.clear();
      _pattern.clear();
      _confirmPattern.clear();
      _confirmingPin = false;
      _confirmingPattern = false;
      _dirty = true;
      _error = null;
    });
  }

  Future<void> _requestClose() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    final action = await showDialog<_UnsavedCredentialAction>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('是否保存设置？'),
        content: const Text('你已经修改了解锁凭据，离开前是否保存？'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_UnsavedCredentialAction.keepEditing),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_UnsavedCredentialAction.discard),
            child: const Text('不保存'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_UnsavedCredentialAction.save),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _UnsavedCredentialAction.save:
        _save();
        break;
      case _UnsavedCredentialAction.discard:
        Navigator.of(context).pop();
        break;
      case _UnsavedCredentialAction.keepEditing:
      case null:
        break;
    }
  }

  void _save() {
    final draft = _buildDraft();
    if (draft == null) return;
    Navigator.of(context).pop(draft);
  }

  _CredentialDraft? _buildDraft() {
    final secret = _type == AppLockCredentialType.pattern
        ? _pattern.join('-')
        : _secretController.text;
    try {
      _validateSecret(_type, secret, _customPinLength);
    } on StateError catch (error) {
      setState(() => _error = error.message);
      return null;
    }
    final confirm = _type == AppLockCredentialType.pattern
        ? _confirmPattern.join('-')
        : _confirmController.text;
    if (secret != confirm) {
      setState(() => _error = '两次输入不一致');
      return null;
    }
    return _CredentialDraft(
      type: _type,
      secret: secret,
      customPinLength: _customPinLength,
    );
  }

  void _validateSecret(
    AppLockCredentialType type,
    String secret,
    int customPinLength,
  ) {
    final digitOnly = RegExp(r'^\d+$');
    switch (type) {
      case AppLockCredentialType.fourDigitPin:
        if (secret.length != 4 || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 4 位纯数字 PIN');
        }
      case AppLockCredentialType.sixDigitPin:
        if (secret.length != 6 || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 6 位纯数字 PIN');
        }
      case AppLockCredentialType.customDigitPin:
        if (secret.length != customPinLength || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 $customPinLength 位纯数字 PIN');
        }
      case AppLockCredentialType.pattern:
        final points = secret.split('-').where((item) => item.isNotEmpty);
        if (points.length < 4) {
          throw StateError('图案 PIN 至少连接 4 个点');
        }
      case AppLockCredentialType.password:
        final hasLetter = RegExp(r'[A-Za-z]').hasMatch(secret);
        final hasDigit = RegExp(r'\d').hasMatch(secret);
        final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(secret);
        if (secret.length < 4 || !hasLetter || !hasDigit || !hasSymbol) {
          throw StateError('密码至少 4 个字符，并包含字母、数字和符号');
        }
    }
  }

  String _typeText(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin => '4 位纯数字 PIN',
      AppLockCredentialType.sixDigitPin => '6 位纯数字 PIN',
      AppLockCredentialType.customDigitPin => '自定义位数数字 PIN',
      AppLockCredentialType.pattern => '图案 PIN',
      AppLockCredentialType.password => '字母数字符号混合密码',
    };
  }

  IconData _typeIcon(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin ||
      AppLockCredentialType.sixDigitPin ||
      AppLockCredentialType.customDigitPin =>
        Icons.pin_outlined,
      AppLockCredentialType.pattern => Icons.gesture,
      AppLockCredentialType.password => Icons.password_outlined,
    };
  }
}

enum _UnsavedCredentialAction { save, discard, keepEditing }

class _CredentialPinDots extends StatelessWidget {
  const _CredentialPinDots({
    required this.expectedLength,
    required this.currentLength,
  });

  final int expectedLength;
  final int currentLength;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        expectedLength,
        (index) => Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                index < currentLength ? scheme.primary : scheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _CredentialPinPad extends StatelessWidget {
  const _CredentialPinPad({
    required this.onDigit,
    required this.onBackspace,
    required this.onClear,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 3,
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.65,
      children: [
        for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9'])
          FilledButton(
            onPressed: () => onDigit(d),
            child: Text(d),
          ),
        OutlinedButton(onPressed: onClear, child: const Text('清空')),
        FilledButton(onPressed: () => onDigit('0'), child: const Text('0')),
        IconButton.filledTonal(
          onPressed: onBackspace,
          icon: const Icon(Icons.backspace_outlined),
        ),
      ],
    );
  }
}
