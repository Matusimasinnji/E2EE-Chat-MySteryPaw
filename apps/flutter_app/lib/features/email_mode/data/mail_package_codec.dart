import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'mail_package_models.dart';

typedef MailSignatureVerifier = bool Function({
  required String canonicalHash,
  required String signature,
  required String signatureAlgorithm,
});

class MailPackageValidationResult {
  const MailPackageValidationResult(this.envelope);

  final MailPackageEnvelope envelope;
}

class MailPackageCodec {
  static const subject = '[E2EE-CHAT] PACKAGE';
  static const debugSubject = '[E2EE-CHAT] DEBUG PACKAGE';
  static const beginMarker = '-----BEGIN E2EE CHAT MAIL PACKAGE-----';
  static const endMarker = '-----END E2EE CHAT MAIL PACKAGE-----';

  static const allowedEnvelopeFields = <String>{
    'type',
    'version',
    'protocolVersion',
    'packageId',
    'routingHint',
    'keyHint',
    'createdAtBucket',
    'cipherSuite',
    'payloadCiphertext',
    'payloadNonce',
    'integrity',
  };

  static const forbiddenEnvelopeFields = <String>{
    'messageSeq',
    'previousEnvelopeHash',
    'conversationEpoch',
    'payloadKind',
    'innerType',
    'receipt',
    'keyPackage',
    'resendRequest',
    'revoke',
    'keyVersion',
    'conversationId',
    'conversationIdHash',
    'senderDeviceId',
    'senderDeviceIdHash',
    'recipientUserId',
    'recipientDeviceId',
    'contactName',
    'conversationName',
    'messageSummary',
    'attachmentName',
    'mimeType',
    'attachmentCount',
    'attachmentSize',
    'chunkIndex',
    'chunkCount',
  };

  String encodeEnvelope(MailPackageEnvelope envelope) {
    return _base64UrlNoPadding(utf8.encode(canonicalJson(envelope.toJson())));
  }

  MailPackageEnvelope decodeEnvelope(String encoded) {
    final decoded = utf8.decode(_base64UrlDecode(encoded.trim()));
    final value = jsonDecode(decoded);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('加密包格式错误');
    }
    _assertPrivacyBoundary(value);
    return MailPackageEnvelope.fromJson(value);
  }

  String buildMailBody(MailPackageEnvelope envelope) {
    return [
      '这是一封 E2EE Chat 邮箱模式加密包。',
      '请在 E2EE Chat 中导入以下内容。',
      '',
      beginMarker,
      encodeEnvelope(envelope),
      endMarker,
    ].join('\n');
  }

  MailPackageEnvelope parseMailBody(String text) {
    final encoded = extractEncodedPackage(text);
    return decodeEnvelope(encoded);
  }

  String extractEncodedPackage(String text) {
    final begin = text.indexOf(beginMarker);
    final end = text.indexOf(endMarker);
    if (begin < 0 || end < 0 || end <= begin) {
      throw const FormatException('无法识别邮箱加密包');
    }
    final bodyStart = begin + beginMarker.length;
    final encoded = text.substring(bodyStart, end).trim().replaceAll('\n', '');
    if (encoded.isEmpty) {
      throw const FormatException('加密包格式错误');
    }
    return encoded;
  }

  MailPackageValidationResult validateEnvelope(
    MailPackageEnvelope envelope, {
    Set<String> importedPackageIds = const {},
    MailSignatureVerifier? verifySignature,
  }) {
    if (envelope.type != MailPackageEnvelope.packageType ||
        envelope.version != MailPackageEnvelope.currentVersion) {
      throw const FormatException('加密包格式错误');
    }
    if (envelope.protocolVersion > MailPackageEnvelope.currentProtocolVersion) {
      throw const FormatException('该邮箱加密包需要更新 App 后才能导入');
    }
    if (importedPackageIds.contains(envelope.packageId)) {
      throw const FormatException('该加密包已经导入过');
    }
    _assertPrivacyBoundary(envelope.toJson());
    final expectedHash = canonicalHash(envelope);
    if (envelope.integrity.canonicalHash != expectedHash) {
      throw const FormatException('加密包已被修改或损坏');
    }
    if (verifySignature != null &&
        !verifySignature(
          canonicalHash: expectedHash,
          signature: envelope.integrity.senderSignature,
          signatureAlgorithm: envelope.integrity.signatureAlgorithm,
        )) {
      throw const FormatException('加密包签名验证失败');
    }
    return MailPackageValidationResult(envelope);
  }

  String canonicalHash(MailPackageEnvelope envelope) {
    final canonical = canonicalJson(envelope.toJson(includeSignature: false));
    return 'sha256:${sha256.convert(utf8.encode(canonical))}';
  }

  String canonicalJson(Object? value) {
    return jsonEncode(_canonicalValue(value));
  }

  MailPackageEnvelope buildEnvelope({
    required String packageId,
    required String routingHint,
    required String keyHint,
    required int createdAtBucket,
    required String payloadCiphertext,
    required String payloadNonce,
    required String senderSignature,
    String signatureAlgorithm = 'ed25519',
    String cipherSuite = MailPackageEnvelope.defaultCipherSuite,
  }) {
    final draft = MailPackageEnvelope(
      type: MailPackageEnvelope.packageType,
      version: MailPackageEnvelope.currentVersion,
      protocolVersion: MailPackageEnvelope.currentProtocolVersion,
      packageId: packageId,
      routingHint: routingHint,
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      cipherSuite: cipherSuite,
      payloadCiphertext: payloadCiphertext,
      payloadNonce: payloadNonce,
      integrity: MailPackageIntegrity(
        canonicalHash: '',
        signatureAlgorithm: signatureAlgorithm,
        senderSignature: '',
      ),
    );
    return draft.copyWith(
      integrity: MailPackageIntegrity(
        canonicalHash: canonicalHash(draft),
        signatureAlgorithm: signatureAlgorithm,
        senderSignature: senderSignature,
      ),
    );
  }

  Object? _canonicalValue(Object? value) {
    if (value == null) return null;
    if (value is Map) {
      final result = <String, Object?>{};
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      for (final key in keys) {
        final child = value[key];
        if (child == null) continue;
        if (key == 'senderSignature' || key == 'canonicalHash') continue;
        result[key] = _canonicalValue(child);
      }
      return result;
    }
    if (value is Iterable) {
      return value.map(_canonicalValue).toList(growable: false);
    }
    return value;
  }

  void _assertPrivacyBoundary(Map<String, dynamic> value) {
    for (final field in value.keys) {
      if (!allowedEnvelopeFields.contains(field)) {
        throw FormatException('外层包含不允许的字段：$field');
      }
      if (forbiddenEnvelopeFields.contains(field)) {
        throw FormatException('外层包含敏感字段：$field');
      }
    }
    final jsonText = jsonEncode(value);
    for (final field in forbiddenEnvelopeFields) {
      if (jsonText.contains('"$field"')) {
        throw FormatException('外层包含敏感字段：$field');
      }
    }
  }

  String _base64UrlNoPadding(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  List<int> _base64UrlDecode(String input) {
    final normalized = input.replaceAll(RegExp(r'\s+'), '');
    final padded = normalized.padRight(
      normalized.length + (4 - normalized.length % 4) % 4,
      '=',
    );
    return base64Url.decode(padded);
  }
}
