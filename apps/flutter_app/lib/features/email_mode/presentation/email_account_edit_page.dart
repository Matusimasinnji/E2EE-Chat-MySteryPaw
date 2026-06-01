import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_provider_presets.dart';

class EmailAccountEditPage extends ConsumerStatefulWidget {
  const EmailAccountEditPage({this.accountId, super.key});

  final String? accountId;

  @override
  ConsumerState<EmailAccountEditPage> createState() =>
      _EmailAccountEditPageState();
}

class _EmailAccountEditPageState extends ConsumerState<EmailAccountEditPage> {
  EmailProviderPreset _provider = emailProviderPresets.first;
  EmailAccountRole _role = EmailAccountRole.sendAndReceive;
  EmailAuthType _authType = EmailAuthType.appPassword;
  final _displayName = TextEditingController();
  final _emailAddress = TextEditingController();
  final _smtpHost =
      TextEditingController(text: emailProviderPresets.first.smtpHost);
  final _smtpPort = TextEditingController(
    text: emailProviderPresets.first.smtpPort.toString(),
  );
  final _imapHost =
      TextEditingController(text: emailProviderPresets.first.imapHost);
  final _imapPort = TextEditingController(
    text: emailProviderPresets.first.imapPort.toString(),
  );
  final _credential = TextEditingController();
  bool _smtpSecure = emailProviderPresets.first.smtpSecure;
  bool _imapSecure = emailProviderPresets.first.imapSecure;
  bool _enabled = true;
  bool _isDefaultSender = false;
  bool _autoScanEnabled = false;
  final _autoScanInterval = TextEditingController(text: '0');
  final _autoScanLimit = TextEditingController(text: '20');
  bool _saving = false;
  bool _loaded = false;
  EmailAccount? _editing;

  @override
  void dispose() {
    _displayName.dispose();
    _emailAddress.dispose();
    _smtpHost.dispose();
    _smtpPort.dispose();
    _imapHost.dispose();
    _imapPort.dispose();
    _credential.dispose();
    _autoScanInterval.dispose();
    _autoScanLimit.dispose();
    super.dispose();
  }

  Future<void> _loadIfNeeded() async {
    if (_loaded || widget.accountId == null) return;
    _loaded = true;
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final accounts =
        await ref.read(emailModeRepositoryProvider).listAccounts(userId);
    EmailAccount? account;
    for (final item in accounts) {
      if (item.id == widget.accountId) {
        account = item;
        break;
      }
    }
    if (account == null || !mounted) return;
    setState(() {
      _editing = account;
      _provider = emailProviderPresetById(account!.providerId);
      _role = account.role;
      _authType = account.authType;
      _displayName.text = account.displayName;
      _emailAddress.text = account.emailAddress;
      _smtpHost.text = account.smtpHost;
      _smtpPort.text = account.smtpPort.toString();
      _imapHost.text = account.imapHost;
      _imapPort.text = account.imapPort.toString();
      _smtpSecure = account.smtpSecure;
      _imapSecure = account.imapSecure;
      _enabled = account.enabled;
      _isDefaultSender = account.isDefaultSender;
      _autoScanEnabled = account.autoScanEnabled;
      _autoScanInterval.text = account.autoScanIntervalMinutes.toString();
      _autoScanLimit.text = account.autoScanLimit.toString();
    });
  }

  void _applyProvider(EmailProviderPreset preset) {
    setState(() {
      _provider = preset;
      if (!preset.isCustom) {
        _smtpHost.text = preset.smtpHost;
        _smtpPort.text = preset.smtpPort.toString();
        _imapHost.text = preset.imapHost;
        _imapPort.text = preset.imapPort.toString();
        _smtpSecure = preset.smtpSecure;
        _imapSecure = preset.imapSecure;
      }
    });
  }

  Future<void> _save() async {
    final userId = ref.read(sessionControllerProvider).user?.id;
    if (userId == null) return;
    final email = _emailAddress.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showSnack('请输入有效邮箱地址');
      return;
    }
    if (_role.canSend && _smtpHost.text.trim().isEmpty) {
      _showSnack('发件账号需要 SMTP 服务器');
      return;
    }
    if (_role.canReceive && _imapHost.text.trim().isEmpty) {
      _showSnack('收件账号需要 IMAP 服务器');
      return;
    }

    setState(() => _saving = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final previous = _editing;
    final credentialText = _credential.text.trim();
    final account = EmailAccount(
      id: previous?.id ?? _newId('mail_acct'),
      userId: userId,
      displayName:
          _displayName.text.trim().isEmpty ? email : _displayName.text.trim(),
      emailAddress: email,
      providerId: _provider.id,
      role: _role,
      smtpHost: _smtpHost.text.trim(),
      smtpPort: int.tryParse(_smtpPort.text.trim()) ?? _provider.smtpPort,
      smtpSecure: _smtpSecure,
      imapHost: _imapHost.text.trim(),
      imapPort: int.tryParse(_imapPort.text.trim()) ?? _provider.imapPort,
      imapSecure: _imapSecure,
      authType: _authType,
      credentialRef: previous?.credentialRef ?? _newId('mail_cred'),
      enabled: _enabled,
      isDefaultSender: _isDefaultSender && _role.canSend,
      autoScanEnabled: _autoScanEnabled && _role.canReceive,
      autoScanIntervalMinutes:
          int.tryParse(_autoScanInterval.text.trim())?.clamp(0, 1440) ?? 0,
      autoScanLimit: int.tryParse(_autoScanLimit.text.trim())?.clamp(1, 200) ??
          previous?.autoScanLimit ??
          20,
      autoScanFailureCount: previous?.autoScanFailureCount ?? 0,
      autoScanPausedAt: previous?.autoScanPausedAt,
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
      lastSendSuccessAt: previous?.lastSendSuccessAt,
      lastReceiveSuccessAt: previous?.lastReceiveSuccessAt,
      localCheckAt: previous?.localCheckAt,
      lastError: previous?.lastError,
    );
    await ref.read(emailModeRepositoryProvider).saveAccount(
          account,
          credentialSecret: credentialText.isEmpty ? null : credentialText,
        );
    ref.invalidate(emailAccountsProvider);
    if (mounted) Navigator.of(context).pop();
  }

  String _newId(String prefix) {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${prefix}_$hex';
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loadIfNeeded(),
      builder: (context, snapshot) {
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.accountId == null ? '添加邮箱账号' : '编辑邮箱账号'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              DropdownButtonFormField<EmailProviderPreset>(
                initialValue: _provider,
                decoration: const InputDecoration(labelText: '邮箱服务商'),
                items: [
                  for (final preset in emailProviderPresets)
                    DropdownMenuItem(value: preset, child: Text(preset.name)),
                ],
                onChanged: (value) {
                  if (value != null) _applyProvider(value);
                },
              ),
              const SizedBox(height: 8),
              Text(_provider.authHint),
              Text(
                _provider.helpText,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _displayName,
                decoration: const InputDecoration(labelText: '显示名称'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailAddress,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '邮箱地址'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<EmailAccountRole>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: '账号角色'),
                items: [
                  for (final role in EmailAccountRole.values)
                    DropdownMenuItem(value: role, child: Text(role.label)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _role = value);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用账号'),
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('设为默认发件账号'),
                value: _isDefaultSender,
                onChanged: _role.canSend
                    ? (value) => setState(() => _isDefaultSender = value)
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<EmailAuthType>(
                initialValue: _authType,
                decoration: const InputDecoration(labelText: '认证方式'),
                items: const [
                  DropdownMenuItem(
                    value: EmailAuthType.appPassword,
                    child: Text('应用专用密码 / 授权码'),
                  ),
                  DropdownMenuItem(
                    value: EmailAuthType.oauth,
                    child: Text('OAuth token'),
                  ),
                  DropdownMenuItem(
                    value: EmailAuthType.customPassword,
                    child: Text('自定义密码'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _authType = value);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _credential,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: widget.accountId == null
                      ? '密码 / 授权码 / token'
                      : '新密码 / 授权码 / token（留空则不更换）',
                  helperText: '只保存到系统安全存储，账号列表只保存引用。',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动扫描此收件箱'),
                subtitle: const Text('默认关闭；当前版本以前台轮询为主，后台扫描待接入。'),
                value: _autoScanEnabled,
                onChanged: _role.canReceive
                    ? (value) => setState(() => _autoScanEnabled = value)
                    : null,
              ),
              TextField(
                controller: _autoScanInterval,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '自动扫描间隔（分钟，0 为关闭）',
                ),
              ),
              TextField(
                controller: _autoScanLimit,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '每次扫描最近邮件数'),
              ),
              const SizedBox(height: 20),
              Text('SMTP', style: Theme.of(context).textTheme.titleMedium),
              TextField(
                controller: _smtpHost,
                decoration: const InputDecoration(labelText: 'SMTP Host'),
              ),
              TextField(
                controller: _smtpPort,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'SMTP Port'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('SMTP 使用 TLS/SSL'),
                value: _smtpSecure,
                onChanged: (value) => setState(() => _smtpSecure = value),
              ),
              const SizedBox(height: 12),
              Text('IMAP', style: Theme.of(context).textTheme.titleMedium),
              TextField(
                controller: _imapHost,
                decoration: const InputDecoration(labelText: 'IMAP Host'),
              ),
              TextField(
                controller: _imapPort,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'IMAP Port'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('IMAP 使用 TLS/SSL'),
                value: _imapSecure,
                onChanged: (value) => setState(() => _imapSecure = value),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('保存邮箱账号'),
              ),
            ],
          ),
        );
      },
    );
  }
}
