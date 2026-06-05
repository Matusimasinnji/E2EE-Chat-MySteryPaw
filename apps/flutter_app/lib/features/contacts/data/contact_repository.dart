import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/auth/session_controller.dart';
import '../../conversations/data/conversation_dtos.dart';

bool _looksLikeEmail(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return false;
  return trimmed.contains('@') && trimmed.contains('.');
}

bool _looksLikeInternalUserId(String value) {
  final trimmed = value.trim();
  return trimmed.startsWith('user-');
}

final contactRepositoryProvider = Provider<ContactRepository>((ref) {
  return ContactRepository();
});

final contactsProvider = FutureProvider.autoDispose((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) {
    return Future.value(const <ContactEntry>[]);
  }
  return ref.watch(contactRepositoryProvider).list(userId);
});

class ContactEntry {
  const ContactEntry({
    required this.id,
    required this.email,
    required this.displayName,
    this.contactCode,
    this.isGuest = false,
    this.remark,
    this.conversationId,
    this.blocked = false,
    this.preferredContactKind,
    this.preferredContactValue,
  });

  factory ContactEntry.fromJson(Map<String, dynamic> json) {
    return ContactEntry(
      id: json['id'].toString(),
      email: json['email'].toString(),
      displayName: json['displayName'].toString(),
      contactCode: json['contactCode']?.toString(),
      isGuest: json['isGuest'] == true,
      remark: json['remark']?.toString(),
      conversationId: json['conversationId']?.toString(),
      blocked: json['blocked'] == true,
      preferredContactKind: json['preferredContactKind']?.toString(),
      preferredContactValue: json['preferredContactValue']?.toString(),
    );
  }

  factory ContactEntry.fromUser(UserSearchResult user) {
    final preferredCode = user.contactCode?.trim();
    final hasContactCode = preferredCode != null && preferredCode.isNotEmpty;
    return ContactEntry(
      id: user.id,
      email: user.email,
      displayName: user.displayName,
      contactCode: user.contactCode,
      isGuest: user.isGuest,
      preferredContactKind: hasContactCode ? 'contactCode' : 'email',
      preferredContactValue: hasContactCode ? preferredCode : user.email,
    );
  }

  final String id;
  final String email;
  final String displayName;
  final String? contactCode;
  final bool isGuest;
  final String? remark;
  final String? conversationId;
  final bool blocked;
  final String? preferredContactKind; // email | contactCode
  final String? preferredContactValue;

  String? get effectiveContactCode {
    final code = contactCode?.trim();
    if (code != null && code.isNotEmpty) {
      return code;
    }
    if (preferredContactKind == 'contactCode') {
      final preferred = preferredContactValue?.trim();
      if (preferred != null && preferred.isNotEmpty) {
        return preferred;
      }
    }
    return null;
  }

  String? get effectiveEmail {
    final trimmed = email.trim();
    if (_looksLikeEmail(trimmed)) {
      return trimmed;
    }
    if (_looksLikeInternalUserId(trimmed)) {
      return null;
    }
    if (preferredContactKind == 'email') {
      final preferred = preferredContactValue?.trim();
      if (preferred != null && _looksLikeEmail(preferred)) {
        return preferred;
      }
    }
    return null;
  }

  String? get qrContactKind {
    if (effectiveContactCode != null) {
      return 'contactCode';
    }
    if (effectiveEmail != null) {
      return 'email';
    }
    return null;
  }

  String? get qrContactValue => effectiveContactCode ?? effectiveEmail;

  String get summaryText {
    final lines = <String>[];
    final safeEmail = effectiveEmail;
    final safeContactCode = effectiveContactCode;
    if (safeEmail != null) {
      lines.add(safeEmail);
    }
    if (safeContactCode != null) {
      lines.add('联络码：$safeContactCode');
    }
    if (lines.isEmpty) {
      return '已从聊天保存，暂无联络码';
    }
    return lines.join('\n');
  }

  bool get showsMultipleIdentityLines =>
      effectiveEmail != null && effectiveContactCode != null;

  String get title =>
      remark == null || remark!.trim().isEmpty ? displayName : remark!.trim();

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'displayName': displayName,
        'contactCode': contactCode,
        'isGuest': isGuest,
        'remark': remark,
        'conversationId': conversationId,
        'blocked': blocked,
        'preferredContactKind': preferredContactKind,
        'preferredContactValue': preferredContactValue,
      };

  ContactEntry copyWith({
    String? email,
    String? displayName,
    String? contactCode,
    bool? isGuest,
    String? remark,
    String? conversationId,
    bool? blocked,
    String? preferredContactKind,
    String? preferredContactValue,
  }) {
    return ContactEntry(
      id: id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      contactCode: contactCode ?? this.contactCode,
      isGuest: isGuest ?? this.isGuest,
      remark: remark ?? this.remark,
      conversationId: conversationId ?? this.conversationId,
      blocked: blocked ?? this.blocked,
      preferredContactKind: preferredContactKind ?? this.preferredContactKind,
      preferredContactValue:
          preferredContactValue ?? this.preferredContactValue,
    );
  }
}

class ContactRepository {
  ContactRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _key(String userId) => 'contacts.$userId';

  Future<List<ContactEntry>> list(String userId) async {
    final raw = await _storage.read(key: _key(userId));
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      return const [];
    }
    final contacts = decoded
        .whereType<Map<String, dynamic>>()
        .map(ContactEntry.fromJson)
        .toList(growable: false);
    final normalized = contacts.map(_normalizeEntry).toList(growable: false);
    if (jsonEncode(normalized.map((contact) => contact.toJson()).toList()) !=
        raw) {
      await save(userId, normalized);
    }
    return normalized;
  }

  Future<void> save(String userId, List<ContactEntry> contacts) {
    return _storage.write(
      key: _key(userId),
      value: jsonEncode(contacts.map((contact) => contact.toJson()).toList()),
    );
  }

  Future<void> add(String userId, UserSearchResult user) async {
    return addEntry(userId, ContactEntry.fromUser(user));
  }

  Future<void> addEntry(String userId, ContactEntry entry) async {
    final contacts = await list(userId);
    ContactEntry? existing;
    for (final contact in contacts) {
      if (contact.id == entry.id) {
        existing = contact;
        break;
      }
    }
    final merged = existing == null
        ? entry
        : existing.copyWith(
            email: entry.email,
            displayName: entry.displayName,
            contactCode: (entry.contactCode != null &&
                    entry.contactCode!.trim().isNotEmpty)
                ? entry.contactCode!.trim()
                : existing.contactCode,
            isGuest: entry.isGuest || existing.isGuest,
            remark: entry.remark ?? existing.remark,
            conversationId: entry.conversationId ?? existing.conversationId,
            preferredContactKind:
                entry.preferredContactKind ?? existing.preferredContactKind,
            preferredContactValue:
                entry.preferredContactValue ?? existing.preferredContactValue,
          );
    final next = [
      merged,
      ...contacts.where((contact) => contact.id != entry.id),
    ];
    await save(userId, next);
  }

  Future<void> remove(String userId, String contactId) async {
    final contacts = await list(userId);
    await save(
      userId,
      contacts.where((contact) => contact.id != contactId).toList(),
    );
  }

  Future<void> updateRemark(
    String userId,
    String contactId,
    String remark,
  ) async {
    final contacts = await list(userId);
    await save(
      userId,
      contacts
          .map(
            (contact) => contact.id == contactId
                ? contact.copyWith(remark: remark.trim())
                : contact,
          )
          .toList(),
    );
  }

  Future<void> attachConversation(
    String userId,
    String contactId,
    String conversationId,
  ) async {
    final contacts = await list(userId);
    await save(
      userId,
      contacts
          .map(
            (contact) => contact.id == contactId
                ? contact.copyWith(conversationId: conversationId)
                : contact,
          )
          .toList(),
    );
  }

  Future<void> setBlocked(
    String userId,
    String contactId,
    bool blocked,
  ) async {
    final contacts = await list(userId);
    await save(
      userId,
      contacts
          .map((contact) => contact.id == contactId
              ? contact.copyWith(blocked: blocked)
              : contact)
          .toList(),
    );
  }

  Future<ContactEntry?> findById(String userId, String contactId) async {
    final contacts = await list(userId);
    for (final contact in contacts) {
      if (contact.id == contactId) return contact;
    }
    return null;
  }

  ContactEntry _normalizeEntry(ContactEntry entry) {
    final normalizedCode = entry.effectiveContactCode;
    final normalizedEmail = entry.effectiveEmail ?? '';
    return ContactEntry(
      id: entry.id,
      email: normalizedEmail,
      displayName: entry.displayName,
      contactCode: normalizedCode,
      isGuest: entry.isGuest,
      remark: entry.remark,
      conversationId: entry.conversationId,
      blocked: entry.blocked,
      preferredContactKind: entry.preferredContactKind,
      preferredContactValue: entry.preferredContactValue,
    );
  }
}
