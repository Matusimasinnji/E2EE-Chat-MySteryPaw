// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_controller.dart';
import '../data/email_account_models.dart';
import '../data/email_mode_repository.dart';
import '../data/email_provider_presets.dart';

class EmailAccountEditPage extends ConsumerStatefulWidget {
  const EmailAccountEditPage({super.key});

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
      text: emailProviderPresets.first.smtpPort.toString());
  final _imapHost =
      TextEditingController(text: emailProviderPresets.first.imapHost);
  final _imapPort = TextEditingController(
      text: emailProviderPresets.first.imapPort.toString());
  final _credential = TextEditingController();
  bool _smtpSecure = emailProviderPresets.first.smtpSecure;
  bool _imapSecure = emailProviderPresets.first.imapSecure;
  bool _saving = false;

  @override
  void dispose() {
    _displayName.dispose();
    _emailAddress.dispose();
    _smtpHost.dispose();
    _smtpPort.dispose();
    _imapHost.dispose();
    _imapPort.dispose();
    _credential.dispose();
    super.dispose();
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效邮箱地址')),
      );
      return;
    }
    if (_role.canSend && _smtpHost.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('发件账号需要 SMTP 服务器')),
      );
      return;
    }
    if (_role.canReceive && _imapHost.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('收件账号需要 IMAP 服务器')),
      );
      return;
    }

    setState(() => _saving = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _newId('mail_acct');
    final credentialRef = _newId('mail_cred');
    final account = EmailAccount(
      id: id,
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
      credentialRef: credentialRef,
      enabled: true,
      createdAt: now,
      updatedAt: now,
    );
    await ref.read(emailModeRepositoryProvider).saveAccount(
          account,
          credentialSecret: _credential.text,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('添加邮箱账号')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<EmailProviderPreset>(
            value: _provider,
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
            value: _role,
            decoration: const InputDecoration(labelText: '账号角色'),
            items: [
              for (final role in EmailAccountRole.values)
                DropdownMenuItem(value: role, child: Text(role.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _role = value);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<EmailAuthType>(
            value: _authType,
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
            decoration: const InputDecoration(
              labelText: '密码 / 授权码 / token',
              helperText: '仅保存到系统安全存储，账号列表只保存引用。',
            ),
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
  }
}
