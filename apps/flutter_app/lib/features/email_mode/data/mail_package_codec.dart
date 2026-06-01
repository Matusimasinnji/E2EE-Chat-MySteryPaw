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
  static const legacyBeginMarker = '-----BEGIN E2EE-CHAT MAIL PACKAGE-----';
  static const legacyEndMarker = '-----END E2EE-CHAT MAIL PACKAGE-----';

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
    final canonical = canonicalJson(
      envelope.toJson(),
      omitIntegritySelfFields: false,
    );
    return _base64UrlNoPadding(utf8.encode(canonical));
  }

  MailPackageEnvelope decodeEnvelope(String encoded) {
    final decoded = utf8.decode(_base64UrlDecode(encoded.trim()));
    final value = jsonDecode(decoded);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid mail package envelope.');
    }
    _assertPrivacyBoundary(value);
    return MailPackageEnvelope.fromJson(value);
  }

  String buildMailBody(MailPackageEnvelope envelope) {
    return [
      '\u8fd9\u662f\u4e00\u5c01 E2EE Chat \u90ae\u7bb1\u6a21\u5f0f\u52a0\u5bc6\u5305\u3002',
      '\u8bf7\u5728 E2EE Chat \u4e2d\u5bfc\u5165\u4ee5\u4e0b\u5185\u5bb9\u3002',
      '',
      beginMarker,
      encodeEnvelope(envelope),
      endMarker,
    ].join('\n');
  }

  MailPackageEnvelope parseMailBody(String text) {
    return decodeEnvelope(extractEncodedPackage(text));
  }

  List<String> extractEncodedPackages(String text) {
    final result = <String>[];
    for (final markers in const [
      [beginMarker, endMarker],
      [legacyBeginMarker, legacyEndMarker],
    ]) {
      var offset = 0;
      while (offset < text.length) {
        final begin = text.indexOf(markers[0], offset);
        if (begin < 0) break;
        final end = text.indexOf(markers[1], begin + markers[0].length);
        if (end < 0 || end <= begin) break;
        final bodyStart = begin + markers[0].length;
        final encoded = text
            .substring(bodyStart, end)
            .trim()
            .replaceAll(RegExp(r'\s+'), '');
        if (encoded.isNotEmpty) result.add(encoded);
        offset = end + markers[1].length;
      }
    }
    if (result.isEmpty) {
      throw const FormatException('Unable to recognize mail package.');
    }
    return result;
  }

  String extractEncodedPackage(String text) {
    return extractEncodedPackages(text).first;
  }

  MailPackageValidationResult validateEnvelope(
    MailPackageEnvelope envelope, {
    Set<String> importedPackageIds = const {},
    MailSignatureVerifier? verifySignature,
  }) {
    if (envelope.type != MailPackageEnvelope.packageType ||
        envelope.version != MailPackageEnvelope.currentVersion) {
      throw const FormatException('Invalid mail package envelope.');
    }
    if (envelope.protocolVersion > MailPackageEnvelope.currentProtocolVersion) {
      throw const FormatException(
        'This mail package requires a newer app version.',
      );
    }
    if (importedPackageIds.contains(envelope.packageId)) {
      throw const FormatException(
          'This mail package has already been imported.');
    }
    _assertPrivacyBoundary(envelope.toJson());
    final expectedHash = canonicalHash(envelope);
    if (envelope.integrity.canonicalHash != expectedHash) {
      throw const FormatException('Mail package was modified or damaged.');
    }
    if (verifySignature != null &&
        !verifySignature(
          canonicalHash: expectedHash,
          signature: envelope.integrity.senderSignature,
          signatureAlgorithm: envelope.integrity.signatureAlgorithm,
        )) {
      throw const FormatException(
          'Mail package signature verification failed.');
    }
    return MailPackageValidationResult(envelope);
  }

  String canonicalHash(MailPackageEnvelope envelope) {
    final canonical = canonicalJson(
      envelope.toJson(includeSignature: false),
      omitIntegritySelfFields: true,
    );
    return 'sha256:${sha256.convert(utf8.encode(canonical))}';
  }

  String canonicalJson(
    Object? value, {
    bool omitIntegritySelfFields = true,
  }) {
    return jsonEncode(
      _canonicalValue(
        value,
        omitIntegritySelfFields: omitIntegritySelfFields,
      ),
    );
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

  Object? _canonicalValue(
    Object? value, {
    required bool omitIntegritySelfFields,
  }) {
    if (value == null) return null;
    if (value is Map) {
      final result = <String, Object?>{};
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      for (final key in keys) {
        final child = value[key];
        if (child == null) continue;
        if (omitIntegritySelfFields &&
            (key == 'senderSignature' || key == 'canonicalHash')) {
          continue;
        }
        result[key] = _canonicalValue(
          child,
          omitIntegritySelfFields: omitIntegritySelfFields,
        );
      }
      return result;
    }
    if (value is Iterable) {
      return value
          .map(
            (item) => _canonicalValue(
              item,
              omitIntegritySelfFields: omitIntegritySelfFields,
            ),
          )
          .toList(growable: false);
    }
    return value;
  }

  void _assertPrivacyBoundary(Map<String, dynamic> value) {
    for (final field in value.keys) {
      if (!allowedEnvelopeFields.contains(field)) {
        throw FormatException('Envelope contains disallowed field: $field');
      }
      if (forbiddenEnvelopeFields.contains(field)) {
        throw FormatException('Envelope contains sensitive field: $field');
      }
    }
    final jsonText = jsonEncode(value);
    for (final field in forbiddenEnvelopeFields) {
      if (jsonText.contains('"$field"')) {
        throw FormatException('Envelope contains sensitive field: $field');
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
