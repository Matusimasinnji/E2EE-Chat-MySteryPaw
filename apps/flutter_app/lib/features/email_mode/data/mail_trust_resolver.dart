import 'email_mode_repository.dart';

enum MailTrustState {
  localDevOnly,
  untrusted,
  trusted,
  keyChanged,
  revoked,
}

extension MailTrustStateX on MailTrustState {
  String get label {
    return switch (this) {
      MailTrustState.localDevOnly => '本地开发密钥',
      MailTrustState.untrusted => '未验证发送方',
      MailTrustState.trusted => '已验证发送方',
      MailTrustState.keyChanged => '密钥已变化',
      MailTrustState.revoked => '密钥已撤销',
    };
  }
}

class MailTrustResult {
  const MailTrustResult({
    required this.state,
    required this.label,
    this.senderIdentityPublicKey,
    this.conversationMailKey,
    this.contactId,
    this.email,
  });

  final MailTrustState state;
  final String label;
  final String? senderIdentityPublicKey;
  final String? conversationMailKey;
  final String? contactId;
  final String? email;

  bool get canAutoApply => state == MailTrustState.trusted;
  bool get mustBlockAutoApply =>
      state == MailTrustState.localDevOnly ||
      state == MailTrustState.untrusted ||
      state == MailTrustState.keyChanged ||
      state == MailTrustState.revoked;
}

abstract class MailTrustResolver {
  Future<MailTrustResult> resolveSenderByEmail({
    required String userId,
    required String email,
    String? identityFingerprint,
  });

  Future<MailTrustResult> resolveSenderPublicKey({
    required String senderUserId,
    required String senderDeviceId,
    String? identityFingerprint,
  });

  Future<MailTrustResult> verifySenderTrust({
    required String senderUserId,
    required String senderDeviceId,
    required String identityPublicKey,
  });

  Future<MailTrustResult> resolveConversationMailKey({
    required String conversationId,
    required int keyVersion,
  });

  Future<MailTrustResult> rotateMailKey({
    required String conversationId,
  });
}

class RepositoryMailTrustResolver implements MailTrustResolver {
  RepositoryMailTrustResolver({required EmailModeRepository emailRepository})
      : _emailRepository = emailRepository;

  final EmailModeRepository _emailRepository;

  @override
  Future<MailTrustResult> resolveSenderByEmail({
    required String userId,
    required String email,
    String? identityFingerprint,
  }) async {
    final normalized = email.trim().toLowerCase();
    final contactEmails = await _emailRepository.listAllContactEmails(userId);
    for (final item in contactEmails) {
      if (item.email.trim().toLowerCase() != normalized || item.disabled) {
        continue;
      }
      final storedFingerprint = item.identityPublicKeyFingerprint?.trim() ?? '';
      if (storedFingerprint.isNotEmpty &&
          identityFingerprint != null &&
          identityFingerprint.isNotEmpty &&
          storedFingerprint != identityFingerprint) {
        return MailTrustResult(
          state: MailTrustState.keyChanged,
          label: '发送方身份指纹已变化，已阻止自动处理',
          contactId: item.contactId,
          email: item.email,
        );
      }
      if (item.verified && storedFingerprint.isNotEmpty) {
        return MailTrustResult(
          state: MailTrustState.trusted,
          label: '已验证发送方',
          contactId: item.contactId,
          email: item.email,
        );
      }
      return MailTrustResult(
        state: MailTrustState.untrusted,
        label: '联系人邮箱存在，但身份未验证',
        contactId: item.contactId,
        email: item.email,
      );
    }
    return MailTrustResult(
      state: MailTrustState.untrusted,
      label: '无法解析发送方身份',
      email: normalized,
    );
  }

  @override
  Future<MailTrustResult> resolveSenderPublicKey({
    required String senderUserId,
    required String senderDeviceId,
    String? identityFingerprint,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.untrusted,
      label: '正式发送方公钥解析待接入',
    );
  }

  @override
  Future<MailTrustResult> verifySenderTrust({
    required String senderUserId,
    required String senderDeviceId,
    required String identityPublicKey,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.untrusted,
      label: '正式发送方信任链待接入',
    );
  }

  @override
  Future<MailTrustResult> resolveConversationMailKey({
    required String conversationId,
    required int keyVersion,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.untrusted,
      label: '正式会话邮箱密钥协商待接入',
    );
  }

  @override
  Future<MailTrustResult> rotateMailKey({
    required String conversationId,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.keyChanged,
      label: '密钥已轮换，等待正式信任链确认',
    );
  }
}

class LocalDevMailTrustResolver implements MailTrustResolver {
  const LocalDevMailTrustResolver();

  @override
  Future<MailTrustResult> resolveSenderByEmail({
    required String userId,
    required String email,
    String? identityFingerprint,
  }) async {
    return MailTrustResult(
      state: MailTrustState.localDevOnly,
      label: '本地开发密钥 / 未验证发送方',
      email: email,
    );
  }

  @override
  Future<MailTrustResult> resolveSenderPublicKey({
    required String senderUserId,
    required String senderDeviceId,
    String? identityFingerprint,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.localDevOnly,
      label: '本地开发密钥 / 未验证发送方',
    );
  }

  @override
  Future<MailTrustResult> verifySenderTrust({
    required String senderUserId,
    required String senderDeviceId,
    required String identityPublicKey,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.untrusted,
      label: '未验证发送方',
    );
  }

  @override
  Future<MailTrustResult> resolveConversationMailKey({
    required String conversationId,
    required int keyVersion,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.localDevOnly,
      label: '本地开发密钥',
    );
  }

  @override
  Future<MailTrustResult> rotateMailKey({
    required String conversationId,
  }) async {
    return const MailTrustResult(
      state: MailTrustState.keyChanged,
      label: '密钥已轮换（正式信任链待接入）',
    );
  }
}
