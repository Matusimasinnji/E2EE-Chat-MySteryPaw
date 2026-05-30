import 'dart:async';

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
  AppLockCredentialType _type = AppLockCredentialType.fourDigitPin;
  final _secretController = TextEditingController();
  final _confirmController = TextEditingController();
  final _customLengthController = TextEditingController(text: '4');
  final _idleSecondsController = TextEditingController(text: '60');
  final _failureThresholdController = TextEditingController(text: '10');
  final _pattern = <int>[];

  bool _draftEnabled = false;
  bool _biometricEnabled = false;
  bool _wipeEnabled = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(appLockControllerProvider.notifier).refreshBiometrics());
      final settings = ref.read(appLockControllerProvider).settings;
      _syncFromState(settings);
    });
  }

  @override
  void dispose() {
    _secretController.dispose();
    _confirmController.dispose();
    _customLengthController.dispose();
    _idleSecondsController.dispose();
    _failureThresholdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appLockControllerProvider);
    final settings = state.settings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showDetails = settings.enabled || _draftEnabled;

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
                value: showDetails,
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value) {
                          setState(() {
                            _draftEnabled = true;
                            _error = null;
                          });
                        } else {
                          if (settings.enabled) {
                            unawaited(_disable());
                          } else {
                            setState(() {
                              _draftEnabled = false;
                              _error = null;
                              _secretController.clear();
                              _confirmController.clear();
                              _pattern.clear();
                            });
                          }
                        }
                      },
              ),
            ],
          ),
          if (showDetails) ...[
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
                  title: '解锁方式',
                  subtitle: _typeText(_type),
                  leading: const Icon(Icons.password_outlined),
                  onTap: () => _chooseType(context),
                ),
              ],
            ),
            SettingsGroup(
              title: '解锁凭据',
              children: [
                if (_type == AppLockCredentialType.customDigitPin)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      controller: _customLengthController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: '自定义 PIN 位数',
                        prefixIcon: Icon(Icons.pin_outlined),
                      ),
                    ),
                  ),
                if (_type == AppLockCredentialType.pattern)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: PatternPad(
                      selected: _pattern,
                      onChanged: (next) => setState(() {
                        _pattern
                          ..clear()
                          ..addAll(next);
                        _error = null;
                      }),
                    ),
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      controller: _secretController,
                      obscureText: true,
                      keyboardType: _type == AppLockCredentialType.password
                          ? TextInputType.visiblePassword
                          : TextInputType.number,
                      inputFormatters: _type == AppLockCredentialType.password
                          ? const []
                          : [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: _credentialLabel(_type),
                        prefixIcon: const Icon(Icons.key_outlined),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      controller: _confirmController,
                      obscureText: true,
                      keyboardType: _type == AppLockCredentialType.password
                          ? TextInputType.visiblePassword
                          : TextInputType.number,
                      inputFormatters: _type == AppLockCredentialType.password
                          ? const []
                          : [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: '确认解锁凭据',
                        prefixIcon: Icon(Icons.verified_user_outlined),
                      ),
                    ),
                  ),
                ],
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
                      ? (value) => setState(() => _biometricEnabled = value)
                      : null,
                ),
                SettingsRow(
                  title: '重新检测生物识别',
                  subtitle: '设备支持时才可开启',
                  leading: const Icon(Icons.sensors_outlined),
                  onTap: () =>
                      unawaited(ref.read(appLockControllerProvider.notifier).refreshBiometrics()),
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
                  onChanged: (value) => setState(() => _wipeEnabled = value),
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
                      prefixIcon: Icon(Icons.format_list_numbered),
                    ),
                  ),
                ),
              ],
            ),
            SettingsGroup(
              title: '',
              children: [
                SettingsRow(
                  title: settings.enabled ? '保存设置' : '完成设置并启用',
                  leading: Icon(settings.enabled
                      ? Icons.save_outlined
                      : Icons.check_circle_outline),
                  onTap: _saving ? null : _save,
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
    setState(() {
      _type = settings.credentialType;
      _customLengthController.text = settings.customPinLength.toString();
      _idleSecondsController.text = settings.idleTimeoutSeconds.toString();
      _failureThresholdController.text = settings.failureThreshold.toString();
      _biometricEnabled = settings.biometricEnabled;
      _wipeEnabled = settings.wipeOnFailuresEnabled;
      _draftEnabled = settings.enabled;
      _error = null;
    });
  }

  Future<void> _save() async {
    final current = ref.read(appLockControllerProvider).settings;
    final secret = _type == AppLockCredentialType.pattern
        ? _pattern.join('-')
        : _secretController.text;
    final hasNewSecret = _type == AppLockCredentialType.pattern
        ? _pattern.isNotEmpty
        : _secretController.text.isNotEmpty || _confirmController.text.isNotEmpty;

    if (current.enabled && !hasNewSecret) {
      if (_type != current.credentialType) {
        setState(() => _error = '修改解锁方式时需要重新设置解锁凭据');
        return;
      }
      await ref.read(appLockControllerProvider.notifier).updateSettings(
            current.copyWith(
              customPinLength: int.tryParse(_customLengthController.text) ?? 4,
              idleTimeoutSeconds: int.tryParse(_idleSecondsController.text) ?? 60,
              biometricEnabled: _biometricEnabled,
              wipeOnFailuresEnabled: _wipeEnabled,
              failureThreshold: int.tryParse(_failureThresholdController.text) ?? 10,
            ),
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('应用锁设置已保存')));
      }
      return;
    }

    if (_type != AppLockCredentialType.pattern &&
        _secretController.text != _confirmController.text) {
      setState(() => _error = '两次输入不一致');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(appLockControllerProvider.notifier).enable(
            credentialType: _type,
            secret: secret,
            customPinLength: int.tryParse(_customLengthController.text) ?? 4,
            idleTimeoutSeconds: int.tryParse(_idleSecondsController.text) ?? 60,
            biometricEnabled: _biometricEnabled,
            wipeOnFailuresEnabled: _wipeEnabled,
            failureThreshold: int.tryParse(_failureThresholdController.text) ?? 10,
          );
      _secretController.clear();
      _confirmController.clear();
      _pattern.clear();
      if (mounted) {
        setState(() => _draftEnabled = true);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('应用锁已启用')));
      }
    } on StateError catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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

  Future<void> _chooseType(BuildContext context) async {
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
    if (next != null) {
      setState(() {
        _type = next;
        _secretController.clear();
        _confirmController.clear();
        _pattern.clear();
        _error = null;
      });
    }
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
    if (next != null) {
      setState(() => _idleSecondsController.text = next.toString());
      final current = ref.read(appLockControllerProvider).settings;
      if (current.enabled) {
        await ref.read(appLockControllerProvider.notifier).updateSettings(
              current.copyWith(idleTimeoutSeconds: next),
            );
      }
    }
  }

  String _credentialLabel(AppLockCredentialType type) {
    return switch (type) {
      AppLockCredentialType.fourDigitPin => '输入 4 位纯数字 PIN',
      AppLockCredentialType.sixDigitPin => '输入 6 位纯数字 PIN',
      AppLockCredentialType.customDigitPin => '输入自定义位数数字 PIN',
      AppLockCredentialType.pattern => '选择图案 PIN',
      AppLockCredentialType.password => '输入字母数字符号混合密码',
    };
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

  String _timeoutText(int seconds) {
    if (seconds < 60) return '$seconds 秒无操作后锁定';
    if (seconds < 3600) return '${seconds ~/ 60} 分钟无操作后锁定';
    return '${seconds ~/ 3600} 小时无操作后锁定';
  }
}
