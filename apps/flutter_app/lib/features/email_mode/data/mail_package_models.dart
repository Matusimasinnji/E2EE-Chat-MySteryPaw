class MailPackageIntegrity {
  const MailPackageIntegrity({
    required this.canonicalHash,
    required this.signatureAlgorithm,
    required this.senderSignature,
  });

  final String canonicalHash;
  final String signatureAlgorithm;
  final String senderSignature;

  factory MailPackageIntegrity.fromJson(Map<String, dynamic> json) {
    return MailPackageIntegrity(
      canonicalHash: json['canonicalHash']?.toString() ?? '',
      signatureAlgorithm: json['signatureAlgorithm']?.toString() ?? '',
      senderSignature: json['senderSignature']?.toString() ?? '',
    );
  }

  Map<String, Object?> toJson({bool includeSignature = true}) => {
        'canonicalHash': canonicalHash,
        'signatureAlgorithm': signatureAlgorithm,
        if (includeSignature) 'senderSignature': senderSignature,
      };
}

class MailPackageEnvelope {
  const MailPackageEnvelope({
    required this.type,
    required this.version,
    required this.protocolVersion,
    required this.packageId,
    required this.routingHint,
    required this.keyHint,
    required this.createdAtBucket,
    required this.cipherSuite,
    required this.payloadCiphertext,
    required this.payloadNonce,
    required this.integrity,
  });

  static const packageType = 'e2ee-chat-mail-package';
  static const currentVersion = 1;
  static const currentProtocolVersion = 1;
  static const defaultCipherSuite = 'x25519-chacha20poly1305-ed25519';

  final String type;
  final int version;
  final int protocolVersion;
  final String packageId;
  final String routingHint;
  final String keyHint;
  final int createdAtBucket;
  final String cipherSuite;
  final String payloadCiphertext;
  final String payloadNonce;
  final MailPackageIntegrity integrity;

  factory MailPackageEnvelope.fromJson(Map<String, dynamic> json) {
    final integrity = json['integrity'];
    if (integrity is! Map<String, dynamic>) {
      throw const FormatException('Invalid mail package integrity.');
    }
    return MailPackageEnvelope(
      type: json['type']?.toString() ?? '',
      version: int.tryParse(json['version']?.toString() ?? '') ?? 0,
      protocolVersion:
          int.tryParse(json['protocolVersion']?.toString() ?? '') ?? 0,
      packageId: json['packageId']?.toString() ?? '',
      routingHint: json['routingHint']?.toString() ?? '',
      keyHint: json['keyHint']?.toString() ?? '',
      createdAtBucket:
          int.tryParse(json['createdAtBucket']?.toString() ?? '') ?? 0,
      cipherSuite: json['cipherSuite']?.toString() ?? '',
      payloadCiphertext: json['payloadCiphertext']?.toString() ?? '',
      payloadNonce: json['payloadNonce']?.toString() ?? '',
      integrity: MailPackageIntegrity.fromJson(integrity),
    );
  }

  Map<String, Object?> toJson({bool includeSignature = true}) => {
        'type': type,
        'version': version,
        'protocolVersion': protocolVersion,
        'packageId': packageId,
        'routingHint': routingHint,
        'keyHint': keyHint,
        'createdAtBucket': createdAtBucket,
        'cipherSuite': cipherSuite,
        'payloadCiphertext': payloadCiphertext,
        'payloadNonce': payloadNonce,
        'integrity': integrity.toJson(includeSignature: includeSignature),
      };

  MailPackageEnvelope copyWith({
    String? payloadCiphertext,
    String? payloadNonce,
    MailPackageIntegrity? integrity,
  }) {
    return MailPackageEnvelope(
      type: type,
      version: version,
      protocolVersion: protocolVersion,
      packageId: packageId,
      routingHint: routingHint,
      keyHint: keyHint,
      createdAtBucket: createdAtBucket,
      cipherSuite: cipherSuite,
      payloadCiphertext: payloadCiphertext ?? this.payloadCiphertext,
      payloadNonce: payloadNonce ?? this.payloadNonce,
      integrity: integrity ?? this.integrity,
    );
  }
}

enum MailInnerPayloadType {
  message,
  receipt,
  keyCrossCheck,
  keyPackage,
  resendRequest,
  revoke,
  attachmentManifest,
  attachmentChunk,
}

class MailInnerPayload {
  const MailInnerPayload(this.values);

  final Map<String, Object?> values;

  MailInnerPayloadType get type {
    final raw = values['innerType']?.toString();
    return MailInnerPayloadType.values.firstWhere(
      (type) => type.name == raw,
      orElse: () => throw const FormatException('Unsupported inner payload.'),
    );
  }

  factory MailInnerPayload.fromJson(Map<String, dynamic> json) {
    if (json['innerType'] == null) {
      throw const FormatException('Inner payload type is missing.');
    }
    final typeName = json['innerType']!.toString();
    if (!MailInnerPayloadType.values.any((type) => type.name == typeName)) {
      throw const FormatException('Unsupported inner payload.');
    }
    return MailInnerPayload(Map<String, Object?>.from(json));
  }
}
