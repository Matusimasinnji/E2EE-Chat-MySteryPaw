import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'mail_trust_resolver.dart';

enum MailMessageAutoApplyPolicy {
  previewOnly,
  manualConfirm,
  trustedSenderAutoWrite,
}

enum MailSimpleAutoApplyPolicy {
  manual,
  trustedSenderAutoApply,
}

enum MailAttachmentAutoApplyPolicy {
  cacheOnly,
  manualWriteWhenComplete,
  trustedSenderAutoWrite,
}

class MailAutoApplySettings {
  const MailAutoApplySettings({
    this.messagePolicy = MailMessageAutoApplyPolicy.manualConfirm,
    this.receiptPolicy = MailSimpleAutoApplyPolicy.manual,
    this.revokePolicy = MailSimpleAutoApplyPolicy.manual,
    this.resendRequestPolicy = MailSimpleAutoApplyPolicy.manual,
    this.attachmentPolicy = MailAttachmentAutoApplyPolicy.cacheOnly,
  });

  final MailMessageAutoApplyPolicy messagePolicy;
  final MailSimpleAutoApplyPolicy receiptPolicy;
  final MailSimpleAutoApplyPolicy revokePolicy;
  final MailSimpleAutoApplyPolicy resendRequestPolicy;
  final MailAttachmentAutoApplyPolicy attachmentPolicy;

  factory MailAutoApplySettings.fromJson(Map<String, dynamic> json) {
    return MailAutoApplySettings(
      messagePolicy: MailMessageAutoApplyPolicy.values.firstWhere(
        (value) => value.name == json['messagePolicy']?.toString(),
        orElse: () => MailMessageAutoApplyPolicy.manualConfirm,
      ),
      receiptPolicy: MailSimpleAutoApplyPolicy.values.firstWhere(
        (value) => value.name == json['receiptPolicy']?.toString(),
        orElse: () => MailSimpleAutoApplyPolicy.manual,
      ),
      revokePolicy: MailSimpleAutoApplyPolicy.values.firstWhere(
        (value) => value.name == json['revokePolicy']?.toString(),
        orElse: () => MailSimpleAutoApplyPolicy.manual,
      ),
      resendRequestPolicy: MailSimpleAutoApplyPolicy.values.firstWhere(
        (value) => value.name == json['resendRequestPolicy']?.toString(),
        orElse: () => MailSimpleAutoApplyPolicy.manual,
      ),
      attachmentPolicy: MailAttachmentAutoApplyPolicy.values.firstWhere(
        (value) => value.name == json['attachmentPolicy']?.toString(),
        orElse: () => MailAttachmentAutoApplyPolicy.cacheOnly,
      ),
    );
  }

  Map<String, Object?> toJson() => {
        'messagePolicy': messagePolicy.name,
        'receiptPolicy': receiptPolicy.name,
        'revokePolicy': revokePolicy.name,
        'resendRequestPolicy': resendRequestPolicy.name,
        'attachmentPolicy': attachmentPolicy.name,
      };

  MailAutoApplySettings copyWith({
    MailMessageAutoApplyPolicy? messagePolicy,
    MailSimpleAutoApplyPolicy? receiptPolicy,
    MailSimpleAutoApplyPolicy? revokePolicy,
    MailSimpleAutoApplyPolicy? resendRequestPolicy,
    MailAttachmentAutoApplyPolicy? attachmentPolicy,
  }) {
    return MailAutoApplySettings(
      messagePolicy: messagePolicy ?? this.messagePolicy,
      receiptPolicy: receiptPolicy ?? this.receiptPolicy,
      revokePolicy: revokePolicy ?? this.revokePolicy,
      resendRequestPolicy: resendRequestPolicy ?? this.resendRequestPolicy,
      attachmentPolicy: attachmentPolicy ?? this.attachmentPolicy,
    );
  }
}

class MailAutoApplySettingsRepository {
  MailAutoApplySettingsRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String userId) => 'emailMode.$userId.autoApplySettings';

  Future<MailAutoApplySettings> read(String userId) async {
    final raw = await _storage.read(key: _key(userId));
    if (raw == null || raw.isEmpty) return const MailAutoApplySettings();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      return const MailAutoApplySettings();
    }
    return MailAutoApplySettings.fromJson(decoded);
  }

  Future<void> write(String userId, MailAutoApplySettings settings) {
    return _storage.write(key: _key(userId), value: jsonEncode(settings));
  }
}

class MailAutoApplyDecision {
  const MailAutoApplyDecision({
    required this.allowed,
    required this.reason,
  });

  final bool allowed;
  final String reason;
}

class MailAutoApplyPolicyEvaluator {
  const MailAutoApplyPolicyEvaluator();

  MailAutoApplyDecision canAutoApplyMessage(
    MailAutoApplySettings settings,
    MailTrustResult trust,
  ) {
    if (!_trustedEnough(trust)) {
      return MailAutoApplyDecision(
        allowed: false,
        reason: _blockedReason(trust),
      );
    }
    return MailAutoApplyDecision(
      allowed: settings.messagePolicy ==
          MailMessageAutoApplyPolicy.trustedSenderAutoWrite,
      reason: 'message policy: ${settings.messagePolicy.name}',
    );
  }

  MailAutoApplyDecision canAutoApplySimple(
    MailSimpleAutoApplyPolicy policy,
    MailTrustResult trust,
  ) {
    if (!_trustedEnough(trust)) {
      return MailAutoApplyDecision(
        allowed: false,
        reason: _blockedReason(trust),
      );
    }
    return MailAutoApplyDecision(
      allowed: policy == MailSimpleAutoApplyPolicy.trustedSenderAutoApply,
      reason: 'policy: ${policy.name}',
    );
  }

  MailAutoApplyDecision canAutoApplyAttachment(
    MailAutoApplySettings settings,
    MailTrustResult trust,
  ) {
    if (!_trustedEnough(trust)) {
      return MailAutoApplyDecision(
        allowed: false,
        reason: _blockedReason(trust),
      );
    }
    return MailAutoApplyDecision(
      allowed: settings.attachmentPolicy ==
          MailAttachmentAutoApplyPolicy.trustedSenderAutoWrite,
      reason: 'attachment policy: ${settings.attachmentPolicy.name}',
    );
  }

  bool _trustedEnough(MailTrustResult trust) =>
      trust.state == MailTrustState.trusted;

  String _blockedReason(MailTrustResult trust) {
    return switch (trust.state) {
      MailTrustState.localDevOnly =>
        'local-dev-only packages are never auto-applied',
      MailTrustState.untrusted => 'sender is untrusted',
      MailTrustState.keyChanged => 'sender key changed',
      MailTrustState.revoked => 'sender key was revoked',
      MailTrustState.trusted => 'trusted',
    };
  }
}
