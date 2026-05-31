enum MailTrustState {
  localDevOnly,
  untrusted,
  trusted,
  rotated,
}

class MailTrustResult {
  const MailTrustResult({
    required this.state,
    required this.label,
    this.senderIdentityPublicKey,
    this.conversationMailKey,
  });

  final MailTrustState state;
  final String label;
  final String? senderIdentityPublicKey;
  final String? conversationMailKey;
}

abstract class MailTrustResolver {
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

class LocalDevMailTrustResolver implements MailTrustResolver {
  const LocalDevMailTrustResolver();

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
      state: MailTrustState.rotated,
      label: '密钥已轮换（正式信任链待接入）',
    );
  }
}
