import 'dart:convert';

import 'email_account_models.dart';

enum ContactEmailProfileOperation {
  upsert,
  delete,
}

class ContactEmailProfileUpdate {
  const ContactEmailProfileUpdate({
    required this.contactId,
    required this.identityFingerprint,
    required this.emails,
    required this.operation,
    required this.createdAt,
    required this.signature,
  });

  final String contactId;
  final String identityFingerprint;
  final List<ContactEmailAddress> emails;
  final ContactEmailProfileOperation operation;
  final DateTime createdAt;
  final String signature;

  Map<String, Object?> toJson({bool includeSignature = true}) => {
        'type': 'contact-email-profile-update',
        'version': 1,
        'contactId': contactId,
        'identityFingerprint': identityFingerprint,
        'emails': emails.map((email) => email.toJson()).toList(),
        'operation': operation.name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        if (includeSignature) 'signature': signature,
      };

  String encodeForEncryptedMessage() => jsonEncode(toJson());

  factory ContactEmailProfileUpdate.fromJson(Map<String, dynamic> json) {
    if (json['type'] != 'contact-email-profile-update') {
      throw const FormatException('Invalid contact email profile update.');
    }
    return ContactEmailProfileUpdate(
      contactId: json['contactId']?.toString() ?? '',
      identityFingerprint: json['identityFingerprint']?.toString() ?? '',
      emails: (json['emails'] is List ? json['emails'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(ContactEmailAddress.fromJson)
          .toList(growable: false),
      operation: ContactEmailProfileOperation.values.firstWhere(
        (operation) => operation.name == json['operation']?.toString(),
        orElse: () => ContactEmailProfileOperation.upsert,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(json['createdAt']?.toString() ?? '') ?? 0,
      ),
      signature: json['signature']?.toString() ?? '',
    );
  }
}

class MailDiscoveryCandidate {
  const MailDiscoveryCandidate({
    required this.contactId,
    required this.email,
    required this.identityFingerprint,
    required this.verifiedByPackageSignature,
    required this.discoveredAt,
  });

  final String contactId;
  final String email;
  final String identityFingerprint;
  final bool verifiedByPackageSignature;
  final DateTime discoveredAt;

  ContactEmailAddress toContactEmailAddress() {
    return ContactEmailAddress(
      id: 'mail_${discoveredAt.millisecondsSinceEpoch}_${email.hashCode.abs()}',
      contactId: contactId,
      email: email.trim().toLowerCase(),
      remark: '',
      canReceiveFromThisAddress: true,
      canSendToThisAddress: false,
      isDefaultSendTarget: false,
      isDefaultReceiveIdentity: false,
      verified: verifiedByPackageSignature,
      verificationSource: ContactEmailVerificationSource.mailDiscovery,
      createdAt: discoveredAt,
      updatedAt: discoveredAt,
    );
  }
}
