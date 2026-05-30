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
      EmailAccountHealthStatus.notTested => '未测试',
      EmailAccountHealthStatus.ok => '正常',
      EmailAccountHealthStatus.sendFailed => '发件失败',
      EmailAccountHealthStatus.receiveFailed => '收件失败',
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
    required this.createdAt,
    required this.updatedAt,
    this.lastSendSuccessAt,
    this.lastReceiveSuccessAt,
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
  final int createdAt;
  final int updatedAt;
  final int? lastSendSuccessAt;
  final int? lastReceiveSuccessAt;
  final String? lastError;

  EmailAccountHealthStatus get healthStatus {
    final error = lastError?.toLowerCase() ?? '';
    if (error.contains('smtp') || error.contains('send')) {
      return EmailAccountHealthStatus.sendFailed;
    }
    if (error.contains('imap') || error.contains('receive')) {
      return EmailAccountHealthStatus.receiveFailed;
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
      createdAt: int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      updatedAt: int.tryParse(json['updatedAt']?.toString() ?? '') ?? 0,
      lastSendSuccessAt:
          int.tryParse(json['lastSendSuccessAt']?.toString() ?? ''),
      lastReceiveSuccessAt:
          int.tryParse(json['lastReceiveSuccessAt']?.toString() ?? ''),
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
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        if (lastSendSuccessAt != null) 'lastSendSuccessAt': lastSendSuccessAt,
        if (lastReceiveSuccessAt != null)
          'lastReceiveSuccessAt': lastReceiveSuccessAt,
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
    int? updatedAt,
    int? lastSendSuccessAt,
    int? lastReceiveSuccessAt,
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
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSendSuccessAt: lastSendSuccessAt ?? this.lastSendSuccessAt,
      lastReceiveSuccessAt: lastReceiveSuccessAt ?? this.lastReceiveSuccessAt,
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
