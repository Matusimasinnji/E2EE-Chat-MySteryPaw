enum EmailAccountRole {
  sendOnly,
  receiveOnly,
  sendAndReceive,
}

enum EmailAuthType {
  appPassword,
  oauth,
  customPassword,
}

enum EmailAccountHealthStatus {
  notTested,
  localChecked,
  ok,
  sendFailed,
  receiveFailed,
}

extension EmailAccountRoleX on EmailAccountRole {
  bool get canSend =>
      this == EmailAccountRole.sendOnly ||
      this == EmailAccountRole.sendAndReceive;

  bool get canReceive =>
      this == EmailAccountRole.receiveOnly ||
      this == EmailAccountRole.sendAndReceive;

  String get label {
    return switch (this) {
      EmailAccountRole.sendOnly => '只发件',
      EmailAccountRole.receiveOnly => '只收件',
      EmailAccountRole.sendAndReceive => '收发',
    };
  }
}

extension EmailAccountHealthStatusX on EmailAccountHealthStatus {
  String get label {
    return switch (this) {
      EmailAccountHealthStatus.notTested => '未检查',
      EmailAccountHealthStatus.localChecked => '本地配置已检查',
      EmailAccountHealthStatus.ok => '真实连接正常',
      EmailAccountHealthStatus.sendFailed => '发件配置异常',
      EmailAccountHealthStatus.receiveFailed => '收件配置异常',
    };
  }
}

class EmailAccount {
  const EmailAccount({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.emailAddress,
    required this.providerId,
    required this.role,
    required this.smtpHost,
    required this.smtpPort,
    required this.smtpSecure,
    required this.imapHost,
    required this.imapPort,
    required this.imapSecure,
    required this.authType,
    required this.credentialRef,
    required this.enabled,
    this.isDefaultSender = false,
    this.autoScanEnabled = false,
    this.autoScanIntervalMinutes = 0,
    this.autoScanLimit = 20,
    this.autoScanFailureCount = 0,
    this.autoScanPausedAt,
    required this.createdAt,
    required this.updatedAt,
    this.lastSendSuccessAt,
    this.lastReceiveSuccessAt,
    this.localCheckAt,
    this.lastSmtpCheckAt,
    this.lastImapCheckAt,
    this.lastSmtpError,
    this.lastImapError,
    this.lastError,
  });

  final String id;
  final String userId;
  final String displayName;
  final String emailAddress;
  final String providerId;
  final EmailAccountRole role;
  final String smtpHost;
  final int smtpPort;
  final bool smtpSecure;
  final String imapHost;
  final int imapPort;
  final bool imapSecure;
  final EmailAuthType authType;
  final String credentialRef;
  final bool enabled;
  final bool isDefaultSender;
  final bool autoScanEnabled;
  final int autoScanIntervalMinutes;
  final int autoScanLimit;
  final int autoScanFailureCount;
  final int? autoScanPausedAt;
  final int createdAt;
  final int updatedAt;
  final int? lastSendSuccessAt;
  final int? lastReceiveSuccessAt;
  final int? localCheckAt;
  final int? lastSmtpCheckAt;
  final int? lastImapCheckAt;
  final String? lastSmtpError;
  final String? lastImapError;
  final String? lastError;

  EmailAccountHealthStatus get healthStatus {
    if (lastSmtpError?.isNotEmpty == true) {
      return EmailAccountHealthStatus.sendFailed;
    }
    if (lastImapError?.isNotEmpty == true) {
      return EmailAccountHealthStatus.receiveFailed;
    }
    if (lastSmtpCheckAt != null || lastImapCheckAt != null) {
      return EmailAccountHealthStatus.ok;
    }
    final error = lastError?.toLowerCase() ?? '';
    if (error.contains('smtp') || error.contains('send')) {
      return EmailAccountHealthStatus.sendFailed;
    }
    if (error.contains('imap') || error.contains('receive')) {
      return EmailAccountHealthStatus.receiveFailed;
    }
    if (localCheckAt != null) {
      return EmailAccountHealthStatus.localChecked;
    }
    if (lastSendSuccessAt != null || lastReceiveSuccessAt != null) {
      return EmailAccountHealthStatus.ok;
    }
    return EmailAccountHealthStatus.notTested;
  }

  factory EmailAccount.fromJson(Map<String, dynamic> json) {
    return EmailAccount(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? '',
      emailAddress: json['emailAddress']?.toString() ?? '',
      providerId: json['providerId']?.toString() ?? 'custom',
      role: EmailAccountRole.values.firstWhere(
        (role) => role.name == json['role']?.toString(),
        orElse: () => EmailAccountRole.sendAndReceive,
      ),
      smtpHost: json['smtpHost']?.toString() ?? '',
      smtpPort: int.tryParse(json['smtpPort']?.toString() ?? '') ?? 587,
      smtpSecure: json['smtpSecure'] == true,
      imapHost: json['imapHost']?.toString() ?? '',
      imapPort: int.tryParse(json['imapPort']?.toString() ?? '') ?? 993,
      imapSecure: json['imapSecure'] != false,
      authType: EmailAuthType.values.firstWhere(
        (type) => type.name == json['authType']?.toString(),
        orElse: () => EmailAuthType.appPassword,
      ),
      credentialRef: json['credentialRef']?.toString() ?? '',
      enabled: json['enabled'] != false,
      isDefaultSender: json['isDefaultSender'] == true,
      autoScanEnabled: json['autoScanEnabled'] == true,
      autoScanIntervalMinutes:
          int.tryParse(json['autoScanIntervalMinutes']?.toString() ?? '') ?? 0,
      autoScanLimit:
          int.tryParse(json['autoScanLimit']?.toString() ?? '') ?? 20,
      autoScanFailureCount:
          int.tryParse(json['autoScanFailureCount']?.toString() ?? '') ?? 0,
      autoScanPausedAt:
          int.tryParse(json['autoScanPausedAt']?.toString() ?? ''),
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
      lastSendSuccessAt:
          int.tryParse(json['lastSendSuccessAt']?.toString() ?? ''),
      lastReceiveSuccessAt:
          int.tryParse(json['lastReceiveSuccessAt']?.toString() ?? ''),
      localCheckAt: int.tryParse(json['localCheckAt']?.toString() ?? ''),
      lastSmtpCheckAt: int.tryParse(json['lastSmtpCheckAt']?.toString() ?? ''),
      lastImapCheckAt: int.tryParse(json['lastImapCheckAt']?.toString() ?? ''),
      lastSmtpError: json['lastSmtpError']?.toString(),
      lastImapError: json['lastImapError']?.toString(),
      lastError: json['lastError']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'userId': userId,
        'displayName': displayName,
        'emailAddress': emailAddress,
        'providerId': providerId,
        'role': role.name,
        'smtpHost': smtpHost,
        'smtpPort': smtpPort,
        'smtpSecure': smtpSecure,
        'imapHost': imapHost,
        'imapPort': imapPort,
        'imapSecure': imapSecure,
        'authType': authType.name,
        'credentialRef': credentialRef,
        'enabled': enabled,
        'isDefaultSender': isDefaultSender,
        'autoScanEnabled': autoScanEnabled,
        'autoScanIntervalMinutes': autoScanIntervalMinutes,
        'autoScanLimit': autoScanLimit,
        'autoScanFailureCount': autoScanFailureCount,
        if (autoScanPausedAt != null) 'autoScanPausedAt': autoScanPausedAt,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        if (lastSendSuccessAt != null) 'lastSendSuccessAt': lastSendSuccessAt,
        if (lastReceiveSuccessAt != null)
          'lastReceiveSuccessAt': lastReceiveSuccessAt,
        if (localCheckAt != null) 'localCheckAt': localCheckAt,
        if (lastSmtpCheckAt != null) 'lastSmtpCheckAt': lastSmtpCheckAt,
        if (lastImapCheckAt != null) 'lastImapCheckAt': lastImapCheckAt,
        if (lastSmtpError != null && lastSmtpError!.isNotEmpty)
          'lastSmtpError': lastSmtpError,
        if (lastImapError != null && lastImapError!.isNotEmpty)
          'lastImapError': lastImapError,
        if (lastError != null && lastError!.isNotEmpty) 'lastError': lastError,
      };

  EmailAccount copyWith({
    String? displayName,
    String? emailAddress,
    String? providerId,
    EmailAccountRole? role,
    String? smtpHost,
    int? smtpPort,
    bool? smtpSecure,
    String? imapHost,
    int? imapPort,
    bool? imapSecure,
    EmailAuthType? authType,
    String? credentialRef,
    bool? enabled,
    bool? isDefaultSender,
    bool? autoScanEnabled,
    int? autoScanIntervalMinutes,
    int? autoScanLimit,
    int? autoScanFailureCount,
    int? autoScanPausedAt,
    int? updatedAt,
    int? lastSendSuccessAt,
    int? lastReceiveSuccessAt,
    int? localCheckAt,
    int? lastSmtpCheckAt,
    int? lastImapCheckAt,
    String? lastSmtpError,
    String? lastImapError,
    String? lastError,
  }) {
    return EmailAccount(
      id: id,
      userId: userId,
      displayName: displayName ?? this.displayName,
      emailAddress: emailAddress ?? this.emailAddress,
      providerId: providerId ?? this.providerId,
      role: role ?? this.role,
      smtpHost: smtpHost ?? this.smtpHost,
      smtpPort: smtpPort ?? this.smtpPort,
      smtpSecure: smtpSecure ?? this.smtpSecure,
      imapHost: imapHost ?? this.imapHost,
      imapPort: imapPort ?? this.imapPort,
      imapSecure: imapSecure ?? this.imapSecure,
      authType: authType ?? this.authType,
      credentialRef: credentialRef ?? this.credentialRef,
      enabled: enabled ?? this.enabled,
      isDefaultSender: isDefaultSender ?? this.isDefaultSender,
      autoScanEnabled: autoScanEnabled ?? this.autoScanEnabled,
      autoScanIntervalMinutes:
          autoScanIntervalMinutes ?? this.autoScanIntervalMinutes,
      autoScanLimit: autoScanLimit ?? this.autoScanLimit,
      autoScanFailureCount: autoScanFailureCount ?? this.autoScanFailureCount,
      autoScanPausedAt: autoScanPausedAt ?? this.autoScanPausedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSendSuccessAt: lastSendSuccessAt ?? this.lastSendSuccessAt,
      lastReceiveSuccessAt: lastReceiveSuccessAt ?? this.lastReceiveSuccessAt,
      localCheckAt: localCheckAt ?? this.localCheckAt,
      lastSmtpCheckAt: lastSmtpCheckAt ?? this.lastSmtpCheckAt,
      lastImapCheckAt: lastImapCheckAt ?? this.lastImapCheckAt,
      lastSmtpError: lastSmtpError ?? this.lastSmtpError,
      lastImapError: lastImapError ?? this.lastImapError,
      lastError: lastError ?? this.lastError,
    );
  }
}

class EmailRecipient {
  const EmailRecipient({
    required this.id,
    required this.userId,
    required this.emailAddress,
    required this.remark,
    required this.createdAt,
    required this.updatedAt,
    this.lastUsedAt,
  });

  final String id;
  final String userId;
  final String emailAddress;
  final String remark;
  final int createdAt;
  final int updatedAt;
  final int? lastUsedAt;

  String get title => remark.trim().isEmpty ? emailAddress : remark.trim();

  factory EmailRecipient.fromJson(Map<String, dynamic> json) {
    return EmailRecipient(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      emailAddress: json['emailAddress']?.toString() ?? '',
      remark: json['remark']?.toString() ?? '',
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
      lastUsedAt: int.tryParse(json['lastUsedAt']?.toString() ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'userId': userId,
        'emailAddress': emailAddress,
        'remark': remark,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        if (lastUsedAt != null) 'lastUsedAt': lastUsedAt,
      };
}

enum ContactEmailVerificationSource {
  manual,
  safetyCode,
  qrcode,
  signedMessage,
  mailDiscovery,
  imported,
}

extension ContactEmailVerificationSourceX on ContactEmailVerificationSource {
  String get label {
    return switch (this) {
      ContactEmailVerificationSource.manual => '手动添加',
      ContactEmailVerificationSource.safetyCode => '安全码验证',
      ContactEmailVerificationSource.qrcode => '扫码添加',
      ContactEmailVerificationSource.signedMessage => '对方同步',
      ContactEmailVerificationSource.mailDiscovery => '来信自动发现',
      ContactEmailVerificationSource.imported => '导入',
    };
  }
}

class ContactEmailAddress {
  const ContactEmailAddress({
    required this.id,
    required this.contactId,
    required this.email,
    required this.remark,
    required this.canReceiveFromThisAddress,
    required this.canSendToThisAddress,
    required this.isDefaultSendTarget,
    required this.isDefaultReceiveIdentity,
    required this.verified,
    required this.verificationSource,
    required this.createdAt,
    required this.updatedAt,
    this.disabled = false,
    this.identityPublicKeyFingerprint,
    this.verifiedAt,
  });

  final String id;
  final String contactId;
  final String email;
  final String remark;
  final bool canReceiveFromThisAddress;
  final bool canSendToThisAddress;
  final bool isDefaultSendTarget;
  final bool isDefaultReceiveIdentity;
  final bool verified;
  final ContactEmailVerificationSource verificationSource;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool disabled;
  final String? identityPublicKeyFingerprint;
  final DateTime? verifiedAt;

  String get title => remark.trim().isEmpty ? email : remark.trim();

  bool get canBeDefaultSendTarget =>
      !disabled && canSendToThisAddress && email.trim().isNotEmpty;

  factory ContactEmailAddress.fromJson(Map<String, dynamic> json) {
    return ContactEmailAddress(
      id: json['id']?.toString() ?? '',
      contactId: json['contactId']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      remark: json['remark']?.toString() ?? '',
      canReceiveFromThisAddress: json['canReceiveFromThisAddress'] == true,
      canSendToThisAddress: json['canSendToThisAddress'] != false,
      isDefaultSendTarget: json['isDefaultSendTarget'] == true,
      isDefaultReceiveIdentity: json['isDefaultReceiveIdentity'] == true,
      verified: json['verified'] == true,
      verificationSource: ContactEmailVerificationSource.values.firstWhere(
        (source) => source.name == json['verificationSource']?.toString(),
        orElse: () => ContactEmailVerificationSource.manual,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
      ),
      disabled: json['disabled'] == true,
      identityPublicKeyFingerprint:
          json['identityPublicKeyFingerprint']?.toString(),
      verifiedAt: _optionalDate(json['verifiedAt']),
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'contactId': contactId,
        'email': email,
        'remark': remark,
        'canReceiveFromThisAddress': canReceiveFromThisAddress,
        'canSendToThisAddress': canSendToThisAddress,
        'isDefaultSendTarget': isDefaultSendTarget,
        'isDefaultReceiveIdentity': isDefaultReceiveIdentity,
        'verified': verified,
        'verificationSource': verificationSource.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'disabled': disabled,
        if (identityPublicKeyFingerprint != null &&
            identityPublicKeyFingerprint!.isNotEmpty)
          'identityPublicKeyFingerprint': identityPublicKeyFingerprint,
        if (verifiedAt != null)
          'verifiedAt': verifiedAt!.millisecondsSinceEpoch,
      };

  ContactEmailAddress copyWith({
    String? email,
    String? remark,
    bool? canReceiveFromThisAddress,
    bool? canSendToThisAddress,
    bool? isDefaultSendTarget,
    bool? isDefaultReceiveIdentity,
    bool? verified,
    ContactEmailVerificationSource? verificationSource,
    DateTime? updatedAt,
    bool? disabled,
    String? identityPublicKeyFingerprint,
    DateTime? verifiedAt,
  }) {
    return ContactEmailAddress(
      id: id,
      contactId: contactId,
      email: email ?? this.email,
      remark: remark ?? this.remark,
      canReceiveFromThisAddress:
          canReceiveFromThisAddress ?? this.canReceiveFromThisAddress,
      canSendToThisAddress: canSendToThisAddress ?? this.canSendToThisAddress,
      isDefaultSendTarget: isDefaultSendTarget ?? this.isDefaultSendTarget,
      isDefaultReceiveIdentity:
          isDefaultReceiveIdentity ?? this.isDefaultReceiveIdentity,
      verified: verified ?? this.verified,
      verificationSource: verificationSource ?? this.verificationSource,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      disabled: disabled ?? this.disabled,
      identityPublicKeyFingerprint:
          identityPublicKeyFingerprint ?? this.identityPublicKeyFingerprint,
      verifiedAt: verifiedAt ?? this.verifiedAt,
    );
  }
}

DateTime? _optionalDate(Object? value) {
  final millis = int.tryParse(value?.toString() ?? '');
  if (millis == null || millis <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(millis);
}
