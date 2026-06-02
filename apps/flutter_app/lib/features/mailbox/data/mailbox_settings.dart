import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'mailbox_transport.dart';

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

final mailboxReceiveSettingsProvider =
    FutureProvider.family<MailboxReceiveSettings, String>((ref, userId) {
  return ref.watch(mailboxSettingsProvider).readReceiveSettings(userId);
});

final mailboxComposeSettingsProvider =
    FutureProvider.family<MailboxComposeSettings, String>((ref, userId) {
  return ref.watch(mailboxSettingsProvider).readComposeSettings(userId);
});

final mailboxContactsProvider =
    FutureProvider.family<List<MailboxContact>, String>((ref, userId) {
  return ref.watch(mailboxSettingsProvider).listContacts(userId);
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

enum MailRetentionPeriod {
  oneDay,
  fiveDays,
  fifteenDays,
  thirtyDays,
  halfYear,
  forever,
}

extension MailRetentionPeriodX on MailRetentionPeriod {
  String get label {
    return switch (this) {
      MailRetentionPeriod.oneDay => '1天',
      MailRetentionPeriod.fiveDays => '5天',
      MailRetentionPeriod.fifteenDays => '15天',
      MailRetentionPeriod.thirtyDays => '30天',
      MailRetentionPeriod.halfYear => '半年',
      MailRetentionPeriod.forever => '永久',
    };
  }

  Duration? get duration {
    return switch (this) {
      MailRetentionPeriod.oneDay => const Duration(days: 1),
      MailRetentionPeriod.fiveDays => const Duration(days: 5),
      MailRetentionPeriod.fifteenDays => const Duration(days: 15),
      MailRetentionPeriod.thirtyDays => const Duration(days: 30),
      MailRetentionPeriod.halfYear => const Duration(days: 183),
      MailRetentionPeriod.forever => null,
    };
  }
}

class MailboxReceiveSettings {
  const MailboxReceiveSettings({
    this.inboxName = 'INBOX',
    this.receiveAll = false,
    this.encryptedRetention = MailRetentionPeriod.forever,
    this.plainRetention = MailRetentionPeriod.forever,
  });

  final String inboxName;
  final bool receiveAll;
  final MailRetentionPeriod encryptedRetention;
  final MailRetentionPeriod plainRetention;

  factory MailboxReceiveSettings.fromJson(Map<String, dynamic> json) {
    return MailboxReceiveSettings(
      inboxName: json['inboxName']?.toString().trim().isNotEmpty == true
          ? json['inboxName'].toString()
          : 'INBOX',
      receiveAll: json['receiveAll'] == true,
      encryptedRetention: MailRetentionPeriod.values.firstWhere(
        (period) => period.name == json['encryptedRetention']?.toString(),
        orElse: () => MailRetentionPeriod.forever,
      ),
      plainRetention: MailRetentionPeriod.values.firstWhere(
        (period) => period.name == json['plainRetention']?.toString(),
        orElse: () => MailRetentionPeriod.forever,
      ),
    );
  }

  MailboxReceiveSettings copyWith({
    String? inboxName,
    bool? receiveAll,
    MailRetentionPeriod? encryptedRetention,
    MailRetentionPeriod? plainRetention,
  }) {
    return MailboxReceiveSettings(
      inboxName: inboxName ?? this.inboxName,
      receiveAll: receiveAll ?? this.receiveAll,
      encryptedRetention: encryptedRetention ?? this.encryptedRetention,
      plainRetention: plainRetention ?? this.plainRetention,
    );
  }

  Map<String, Object?> toJson() => {
        'inboxName': inboxName,
        'receiveAll': receiveAll,
        'encryptedRetention': encryptedRetention.name,
        'plainRetention': plainRetention.name,
      };
}

class MailboxComposeSettings {
  const MailboxComposeSettings({
    this.subject = defaultSubject,
    this.body = defaultBody,
  });

  static const defaultSubject = '这是一封使用邮件发送的E2EE消息';
  static const defaultBody =
      '请使用支持此格式的客户端打开附件中的加密包，邮件正文不包含原始消息内容，真实内容已加密保存在附件中，如果你不认识发件人，或不是预期收到此消息，请不要导入附件。';

  final String subject;
  final String body;

  factory MailboxComposeSettings.fromJson(Map<String, dynamic> json) {
    return MailboxComposeSettings(
      subject: json['subject']?.toString().trim().isNotEmpty == true
          ? json['subject'].toString()
          : defaultSubject,
      body: json['body']?.toString().trim().isNotEmpty == true
          ? json['body'].toString()
          : defaultBody,
    );
  }

  MailboxComposeSettings copyWith({String? subject, String? body}) {
    return MailboxComposeSettings(
      subject: subject ?? this.subject,
      body: body ?? this.body,
    );
  }

  Map<String, Object?> toJson() => {
        'subject': subject,
        'body': body,
      };
}

enum MailboxContactSendPreference {
  random,
  fixed,
}

extension MailboxContactSendPreferenceX on MailboxContactSendPreference {
  String get label {
    return switch (this) {
      MailboxContactSendPreference.random => '每次随机选择邮箱',
      MailboxContactSendPreference.fixed => '固定发送到指定邮箱',
    };
  }
}

class MailboxContact {
  const MailboxContact({
    required this.id,
    required this.displayName,
    required this.emailAddresses,
    this.sendPreference = MailboxContactSendPreference.random,
    this.preferredEmail,
    this.remark,
    this.blocked = false,
    this.publicKeyPackageJson,
    this.publicKeyFingerprint,
    this.pendingPublicKeyPackageJson,
    this.pendingPublicKeyFingerprint,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String displayName;
  final List<String> emailAddresses;
  final MailboxContactSendPreference sendPreference;
  final String? preferredEmail;
  final String? remark;
  final bool blocked;
  final String? publicKeyPackageJson;
  final String? publicKeyFingerprint;
  final String? pendingPublicKeyPackageJson;
  final String? pendingPublicKeyFingerprint;
  final int createdAt;
  final int updatedAt;

  factory MailboxContact.fromJson(Map<String, dynamic> json) {
    final emails = json['emailAddresses'];
    return MailboxContact(
      id: json['id']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? '',
      emailAddresses: emails is List
          ? emails
              .map((item) => item.toString().trim())
              .where((item) => item.contains('@'))
              .toList(growable: false)
          : const [],
      sendPreference: MailboxContactSendPreference.values.firstWhere(
        (item) => item.name == json['sendPreference']?.toString(),
        orElse: () => MailboxContactSendPreference.random,
      ),
      preferredEmail: json['preferredEmail']?.toString(),
      remark: json['remark']?.toString(),
      blocked: json['blocked'] == true,
      publicKeyPackageJson: json['publicKeyPackageJson']?.toString(),
      publicKeyFingerprint: json['publicKeyFingerprint']?.toString(),
      pendingPublicKeyPackageJson:
          json['pendingPublicKeyPackageJson']?.toString(),
      pendingPublicKeyFingerprint:
          json['pendingPublicKeyFingerprint']?.toString(),
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
    );
  }

  MailboxContact copyWith({
    String? id,
    String? displayName,
    List<String>? emailAddresses,
    MailboxContactSendPreference? sendPreference,
    String? preferredEmail,
    String? remark,
    bool? blocked,
    String? publicKeyPackageJson,
    String? publicKeyFingerprint,
    String? pendingPublicKeyPackageJson,
    String? pendingPublicKeyFingerprint,
    bool clearPendingPublicKey = false,
    int? createdAt,
    int? updatedAt,
  }) {
    return MailboxContact(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      emailAddresses: emailAddresses ?? this.emailAddresses,
      sendPreference: sendPreference ?? this.sendPreference,
      preferredEmail: preferredEmail ?? this.preferredEmail,
      remark: remark ?? this.remark,
      blocked: blocked ?? this.blocked,
      publicKeyPackageJson: publicKeyPackageJson ?? this.publicKeyPackageJson,
      publicKeyFingerprint: publicKeyFingerprint ?? this.publicKeyFingerprint,
      pendingPublicKeyPackageJson: clearPendingPublicKey
          ? null
          : pendingPublicKeyPackageJson ?? this.pendingPublicKeyPackageJson,
      pendingPublicKeyFingerprint: clearPendingPublicKey
          ? null
          : pendingPublicKeyFingerprint ?? this.pendingPublicKeyFingerprint,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'displayName': displayName,
        'emailAddresses': emailAddresses,
        'sendPreference': sendPreference.name,
        'preferredEmail': preferredEmail,
        'remark': remark,
        'blocked': blocked,
        'publicKeyPackageJson': publicKeyPackageJson,
        'publicKeyFingerprint': publicKeyFingerprint,
        'pendingPublicKeyPackageJson': pendingPublicKeyPackageJson,
        'pendingPublicKeyFingerprint': pendingPublicKeyFingerprint,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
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
  String _receiveSettingsKey(String userId) =>
      'mailbox.$userId.receiveSettings';
  String _composeSettingsKey(String userId) =>
      'mailbox.$userId.composeSettings';
  String _contactsKey(String userId) => 'mailbox.$userId.contacts';
  String _cachedMessagesKey(String userId) => 'mailbox.$userId.cachedMessages';
  String _seenMessageIdsKey(String userId) => 'mailbox.$userId.seenMessageIds';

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

  Future<MailboxReceiveSettings> readReceiveSettings(String userId) async {
    final raw = await _storage.read(key: _receiveSettingsKey(userId));
    if (raw == null || raw.isEmpty) return const MailboxReceiveSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const MailboxReceiveSettings();
      }
      return MailboxReceiveSettings.fromJson(decoded);
    } catch (_) {
      return const MailboxReceiveSettings();
    }
  }

  Future<void> writeReceiveSettings(
    String userId,
    MailboxReceiveSettings settings,
  ) async {
    await _storage.write(
      key: _receiveSettingsKey(userId),
      value: jsonEncode(settings.toJson()),
    );
  }

  Future<MailboxComposeSettings> readComposeSettings(String userId) async {
    final raw = await _storage.read(key: _composeSettingsKey(userId));
    if (raw == null || raw.isEmpty) return const MailboxComposeSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const MailboxComposeSettings();
      }
      return MailboxComposeSettings.fromJson(decoded);
    } catch (_) {
      return const MailboxComposeSettings();
    }
  }

  Future<void> writeComposeSettings(
    String userId,
    MailboxComposeSettings settings,
  ) async {
    await _storage.write(
      key: _composeSettingsKey(userId),
      value: jsonEncode(settings.toJson()),
    );
  }

  Future<List<MailboxContact>> listContacts(String userId) async {
    final raw = await _storage.read(key: _contactsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(MailboxContact.fromJson)
          .where((contact) => contact.id.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsertContact(String userId, MailboxContact contact) async {
    final contacts = [...await listContacts(userId)];
    final index = contacts.indexWhere((item) => item.id == contact.id);
    if (index >= 0) {
      contacts[index] = contact;
    } else {
      contacts.add(contact);
    }
    await _storage.write(
      key: _contactsKey(userId),
      value: jsonEncode(contacts.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> deleteContact(String userId, String contactId) async {
    final contacts = [...await listContacts(userId)]
      ..removeWhere((item) => item.id == contactId);
    await _storage.write(
      key: _contactsKey(userId),
      value: jsonEncode(contacts.map((item) => item.toJson()).toList()),
    );
  }

  Future<List<MailboxMessage>> readCachedMessages(String userId) async {
    final raw = await _storage.read(key: _cachedMessagesKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final messages = decoded
          .whereType<Map<String, dynamic>>()
          .map(MailboxMessage.fromJson)
          .where((message) => message.id.isNotEmpty)
          .toList(growable: false);
      messages.sort((a, b) => b.date.compareTo(a.date));
      return messages;
    } catch (_) {
      return const [];
    }
  }

  Future<void> writeCachedMessages(
    String userId,
    List<MailboxMessage> messages,
  ) async {
    final sorted = messages.toList(growable: false)
      ..sort((a, b) => b.date.compareTo(a.date));
    await _storage.write(
      key: _cachedMessagesKey(userId),
      value: jsonEncode(sorted.take(200).map((item) => item.toJson()).toList()),
    );
  }

  Future<Set<String>> readSeenMessageIds(String userId) async {
    final raw = await _storage.read(key: _seenMessageIdsKey(userId));
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return decoded.map((item) => item.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> writeSeenMessageIds(String userId, Set<String> ids) async {
    await _storage.write(
      key: _seenMessageIdsKey(userId),
      value: jsonEncode(ids.take(1000).toList()),
    );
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
