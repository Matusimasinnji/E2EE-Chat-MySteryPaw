import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final mailboxSettingsProvider = Provider<MailboxSettings>((ref) {
  return MailboxSettings();
});

final mailboxConfiguredProvider = FutureProvider.family<bool, String>((
  ref,
  userId,
) {
  return ref.watch(mailboxSettingsProvider).isConfigured(userId);
});

final mailboxAccountLabelProvider = FutureProvider.family<String?, String>((
  ref,
  userId,
) {
  return ref.watch(mailboxSettingsProvider).accountLabel(userId);
});

final mailboxAccountsProvider =
    FutureProvider.family<List<MailboxAccount>, String>((ref, userId) {
  return ref.watch(mailboxSettingsProvider).listAccounts(userId);
});

class MailboxProviderPreset {
  const MailboxProviderPreset({
    required this.name,
    required this.smtpHost,
    required this.smtpPort,
    required this.smtpSocketMode,
    required this.imapHost,
    required this.imapPort,
    required this.imapSocketMode,
  });

  final String name;
  final String smtpHost;
  final int smtpPort;
  final MailSocketMode smtpSocketMode;
  final String imapHost;
  final int imapPort;
  final MailSocketMode imapSocketMode;
}

enum MailSocketMode {
  ssl,
  startTls,
}

extension MailSocketModeX on MailSocketMode {
  String get label {
    return switch (this) {
      MailSocketMode.ssl => 'SSL/TLS',
      MailSocketMode.startTls => 'STARTTLS',
    };
  }
}

const mailboxProviderPresets = <MailboxProviderPreset>[
  MailboxProviderPreset(
    name: 'QQ邮箱',
    smtpHost: 'smtp.qq.com',
    smtpPort: 465,
    smtpSocketMode: MailSocketMode.ssl,
    imapHost: 'imap.qq.com',
    imapPort: 993,
    imapSocketMode: MailSocketMode.ssl,
  ),
  MailboxProviderPreset(
    name: '163邮箱',
    smtpHost: 'smtp.163.com',
    smtpPort: 465,
    smtpSocketMode: MailSocketMode.ssl,
    imapHost: 'imap.163.com',
    imapPort: 993,
    imapSocketMode: MailSocketMode.ssl,
  ),
  MailboxProviderPreset(
    name: 'Gmail',
    smtpHost: 'smtp.gmail.com',
    smtpPort: 465,
    smtpSocketMode: MailSocketMode.ssl,
    imapHost: 'imap.gmail.com',
    imapPort: 993,
    imapSocketMode: MailSocketMode.ssl,
  ),
  MailboxProviderPreset(
    name: 'Outlook',
    smtpHost: 'smtp.office365.com',
    smtpPort: 587,
    smtpSocketMode: MailSocketMode.startTls,
    imapHost: 'outlook.office365.com',
    imapPort: 993,
    imapSocketMode: MailSocketMode.ssl,
  ),
];

class MailboxAccount {
  const MailboxAccount({
    required this.id,
    required this.provider,
    required this.emailAddress,
    required this.password,
    required this.smtpHost,
    required this.smtpPort,
    required this.smtpSocketMode,
    required this.imapHost,
    required this.imapPort,
    required this.imapSocketMode,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String provider;
  final String emailAddress;
  final String password;
  final String smtpHost;
  final int smtpPort;
  final MailSocketMode smtpSocketMode;
  final String imapHost;
  final int imapPort;
  final MailSocketMode imapSocketMode;
  final int createdAt;
  final int updatedAt;

  factory MailboxAccount.fromJson(Map<String, dynamic> json) {
    return MailboxAccount(
      id: json['id']?.toString() ?? '',
      provider: json['provider']?.toString() ?? '自定义',
      emailAddress: json['emailAddress']?.toString() ?? '',
      password: json['password']?.toString() ?? '',
      smtpHost: json['smtpHost']?.toString() ?? '',
      smtpPort: int.tryParse(json['smtpPort']?.toString() ?? '') ?? 465,
      smtpSocketMode: MailSocketMode.values.firstWhere(
        (mode) => mode.name == json['smtpSocketMode']?.toString(),
        orElse: () => MailSocketMode.ssl,
      ),
      imapHost: json['imapHost']?.toString() ?? '',
      imapPort: int.tryParse(json['imapPort']?.toString() ?? '') ?? 993,
      imapSocketMode: MailSocketMode.values.firstWhere(
        (mode) => mode.name == json['imapSocketMode']?.toString(),
        orElse: () => MailSocketMode.ssl,
      ),
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'provider': provider,
        'emailAddress': emailAddress,
        'password': password,
        'smtpHost': smtpHost,
        'smtpPort': smtpPort,
        'smtpSocketMode': smtpSocketMode.name,
        'imapHost': imapHost,
        'imapPort': imapPort,
        'imapSocketMode': imapSocketMode.name,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

class MailboxSettings {
  MailboxSettings({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _configuredKey(String userId) => 'mailbox.$userId.configured';
  String _accountLabelKey(String userId) => 'mailbox.$userId.accountLabel';
  String _accountsKey(String userId) => 'mailbox.$userId.accounts';

  Future<bool> isConfigured(String userId) async {
    return await _storage.read(key: _configuredKey(userId)) == '1';
  }

  Future<String?> accountLabel(String userId) {
    return _storage.read(key: _accountLabelKey(userId));
  }

  Future<List<MailboxAccount>> listAccounts(String userId) async {
    final raw = await _storage.read(key: _accountsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(MailboxAccount.fromJson)
          .where((account) => account.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<MailboxAccount?> defaultAccount(String userId) async {
    final accounts = await listAccounts(userId);
    return accounts.isEmpty ? null : accounts.first;
  }

  Future<void> upsertAccount(String userId, MailboxAccount account) async {
    final accounts = [...await listAccounts(userId)];
    final index = accounts.indexWhere((item) => item.id == account.id);
    if (index >= 0) {
      accounts[index] = account;
    } else {
      accounts.add(account);
    }
    await _storage.write(
      key: _accountsKey(userId),
      value: jsonEncode(accounts.map((account) => account.toJson()).toList()),
    );
    await markConfigured(
        userId: userId, accountLabel: accounts.first.emailAddress);
  }

  Future<void> markConfigured({
    required String userId,
    required String accountLabel,
  }) async {
    await _storage.write(key: _configuredKey(userId), value: '1');
    await _storage.write(key: _accountLabelKey(userId), value: accountLabel);
  }
}
