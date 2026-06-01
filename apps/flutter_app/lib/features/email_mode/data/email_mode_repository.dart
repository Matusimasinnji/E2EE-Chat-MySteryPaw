import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/auth/session_controller.dart';
import 'email_account_models.dart';

final emailModeRepositoryProvider = Provider<EmailModeRepository>((ref) {
  return EmailModeRepository();
});

final emailAccountsProvider =
    FutureProvider.autoDispose<List<EmailAccount>>((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return Future.value(const <EmailAccount>[]);
  return ref.watch(emailModeRepositoryProvider).listAccounts(userId);
});

final emailRecipientsProvider =
    FutureProvider.autoDispose<List<EmailRecipient>>((ref) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return Future.value(const <EmailRecipient>[]);
  return ref.watch(emailModeRepositoryProvider).listRecipients(userId);
});

final contactEmailAddressesProvider = FutureProvider.autoDispose
    .family<List<ContactEmailAddress>, String>((ref, contactId) {
  final userId = ref.watch(sessionControllerProvider).user?.id;
  if (userId == null) return Future.value(const <ContactEmailAddress>[]);
  return ref
      .watch(emailModeRepositoryProvider)
      .listContactEmails(userId, contactId);
});

class EmailModeRepository {
  EmailModeRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _accountsKey(String userId) => 'emailMode.$userId.accounts';
  String _recipientsKey(String userId) => 'emailMode.$userId.recipients';
  String _contactEmailsKey(String userId, String contactId) =>
      'emailMode.$userId.contactEmails.$contactId';
  String credentialKey(String credentialRef) =>
      'emailMode.credential.$credentialRef';

  Future<List<EmailAccount>> listAccounts(String userId) async {
    final raw = await _storage.read(key: _accountsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(EmailAccount.fromJson)
        .where((account) => account.userId == userId)
        .toList(growable: false);
  }

  Future<void> saveAccount(
    EmailAccount account, {
    String? credentialSecret,
  }) async {
    final accounts = [...await listAccounts(account.userId)];
    final index = accounts.indexWhere((item) => item.id == account.id);
    if (account.isDefaultSender) {
      for (var i = 0; i < accounts.length; i += 1) {
        accounts[i] = accounts[i].copyWith(isDefaultSender: false);
      }
    }
    if (index >= 0) {
      final previous = accounts[index];
      if (previous.credentialRef != account.credentialRef) {
        await deleteCredential(previous.credentialRef);
      }
      accounts[index] = account;
    } else {
      accounts.add(account);
    }
    final hasDefault = accounts.any(
      (item) => item.enabled && item.role.canSend && item.isDefaultSender,
    );
    if (!hasDefault) {
      final firstSendable =
          accounts.indexWhere((item) => item.enabled && item.role.canSend);
      if (firstSendable >= 0) {
        accounts[firstSendable] =
            accounts[firstSendable].copyWith(isDefaultSender: true);
      }
    }
    await _storage.write(
      key: _accountsKey(account.userId),
      value: jsonEncode(accounts.map((account) => account.toJson()).toList()),
    );
    if (credentialSecret != null && credentialSecret.isNotEmpty) {
      await _storage.write(
        key: credentialKey(account.credentialRef),
        value: credentialSecret,
      );
    }
  }

  Future<void> deleteAccount(String userId, String accountId) async {
    final accounts = [...await listAccounts(userId)];
    final removed =
        accounts.where((account) => account.id == accountId).toList();
    accounts.removeWhere((account) => account.id == accountId);
    await _storage.write(
      key: _accountsKey(userId),
      value: jsonEncode(accounts.map((account) => account.toJson()).toList()),
    );
    for (final account in removed) {
      await deleteCredential(account.credentialRef);
    }
    if (!accounts.any((item) => item.isDefaultSender)) {
      final firstSendable =
          accounts.indexWhere((item) => item.enabled && item.role.canSend);
      if (firstSendable >= 0) {
        accounts[firstSendable] =
            accounts[firstSendable].copyWith(isDefaultSender: true);
        await _storage.write(
          key: _accountsKey(userId),
          value:
              jsonEncode(accounts.map((account) => account.toJson()).toList()),
        );
      }
    }
  }

  Future<String?> readCredential(String credentialRef) {
    return _storage.read(key: credentialKey(credentialRef));
  }

  Future<void> deleteCredential(String credentialRef) {
    if (credentialRef.trim().isEmpty) return Future.value();
    return _storage.delete(key: credentialKey(credentialRef));
  }

  Future<void> updateAccountHealth(
    EmailAccount account, {
    int? lastSendSuccessAt,
    int? lastReceiveSuccessAt,
    int? localCheckAt,
    int? lastSmtpCheckAt,
    int? lastImapCheckAt,
    String? lastSmtpError,
    String? lastImapError,
    String? lastError,
  }) {
    return saveAccount(
      account.copyWith(
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        lastSendSuccessAt: lastSendSuccessAt,
        lastReceiveSuccessAt: lastReceiveSuccessAt,
        localCheckAt: localCheckAt,
        lastSmtpCheckAt: lastSmtpCheckAt,
        lastImapCheckAt: lastImapCheckAt,
        lastSmtpError: lastSmtpError,
        lastImapError: lastImapError,
        lastError: lastError,
      ),
    );
  }

  Future<List<EmailRecipient>> listRecipients(String userId) async {
    final raw = await _storage.read(key: _recipientsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(EmailRecipient.fromJson)
        .where((recipient) => recipient.userId == userId)
        .toList(growable: false);
  }

  Future<void> saveRecipient(EmailRecipient recipient) async {
    final recipients = [...await listRecipients(recipient.userId)];
    final index = recipients.indexWhere((item) => item.id == recipient.id);
    if (index >= 0) {
      recipients[index] = recipient;
    } else {
      recipients.add(recipient);
    }
    recipients.sort((a, b) => a.title.compareTo(b.title));
    await _storage.write(
      key: _recipientsKey(recipient.userId),
      value: jsonEncode(
        recipients.map((recipient) => recipient.toJson()).toList(),
      ),
    );
  }

  Future<void> deleteRecipient(String userId, String recipientId) async {
    final recipients = [...await listRecipients(userId)];
    recipients.removeWhere((recipient) => recipient.id == recipientId);
    await _storage.write(
      key: _recipientsKey(userId),
      value: jsonEncode(
        recipients.map((recipient) => recipient.toJson()).toList(),
      ),
    );
  }

  Future<List<ContactEmailAddress>> listContactEmails(
    String userId,
    String contactId,
  ) async {
    final raw = await _storage.read(key: _contactEmailsKey(userId, contactId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final emails = decoded
        .whereType<Map<String, dynamic>>()
        .map(ContactEmailAddress.fromJson)
        .where((item) => item.contactId == contactId)
        .toList(growable: false);
    emails.sort((left, right) {
      if (left.disabled != right.disabled) return left.disabled ? 1 : -1;
      if (left.isDefaultSendTarget != right.isDefaultSendTarget) {
        return left.isDefaultSendTarget ? -1 : 1;
      }
      return left.email.compareTo(right.email);
    });
    return emails;
  }

  Future<List<ContactEmailAddress>> listAllContactEmails(String userId) async {
    final all = await _storage.readAll();
    final prefix = 'emailMode.$userId.contactEmails.';
    final result = <ContactEmailAddress>[];
    for (final entry in all.entries) {
      if (!entry.key.startsWith(prefix) || entry.value.isEmpty) continue;
      final decoded = jsonDecode(entry.value);
      if (decoded is! List) continue;
      result.addAll(
        decoded
            .whereType<Map<String, dynamic>>()
            .map(ContactEmailAddress.fromJson),
      );
    }
    return result;
  }

  Future<void> saveContactEmails(
    String userId,
    String contactId,
    List<ContactEmailAddress> emails,
  ) {
    return _storage.write(
      key: _contactEmailsKey(userId, contactId),
      value: jsonEncode(emails.map((item) => item.toJson()).toList()),
    );
  }

  Future<void> upsertContactEmail(
    String userId,
    ContactEmailAddress email,
  ) async {
    final existing = [...await listContactEmails(userId, email.contactId)];
    final normalized = email.email.trim().toLowerCase();
    final updated = <ContactEmailAddress>[];
    var replaced = false;
    for (final item in existing) {
      final sameId = item.id == email.id;
      final sameEmail = item.email.trim().toLowerCase() == normalized;
      if (sameId || sameEmail) {
        updated.add(email.copyWith(
          email: normalized,
          updatedAt: DateTime.now(),
        ));
        replaced = true;
      } else {
        updated.add(item);
      }
    }
    if (!replaced) {
      updated.add(email.copyWith(
        email: normalized,
        updatedAt: DateTime.now(),
      ));
    }
    await saveContactEmails(
      userId,
      email.contactId,
      _normalizeDefaults(updated),
    );
  }

  Future<void> markContactEmailDisabled(
    String userId,
    String contactId,
    String emailId,
  ) async {
    final emails = await listContactEmails(userId, contactId);
    await saveContactEmails(
      userId,
      contactId,
      _normalizeDefaults(
        emails
            .map((item) => item.id == emailId
                ? item.copyWith(
                    disabled: true,
                    isDefaultSendTarget: false,
                    isDefaultReceiveIdentity: false,
                    updatedAt: DateTime.now(),
                  )
                : item)
            .toList(),
      ),
    );
  }

  Future<void> importContactEmails(
    String userId,
    String contactId,
    List<ContactEmailAddress> incoming,
  ) async {
    final existing = [...await listContactEmails(userId, contactId)];
    for (final incomingEmail in incoming) {
      final normalized = incomingEmail.email.trim().toLowerCase();
      final index = existing.indexWhere(
        (item) => item.email.trim().toLowerCase() == normalized,
      );
      final next = incomingEmail.copyWith(
        email: normalized,
        updatedAt: DateTime.now(),
      );
      if (index >= 0) {
        final current = existing[index];
        existing[index] = current.copyWith(
          remark: next.remark.isNotEmpty ? next.remark : current.remark,
          canReceiveFromThisAddress: next.canReceiveFromThisAddress,
          canSendToThisAddress: next.canSendToThisAddress,
          isDefaultSendTarget: next.isDefaultSendTarget,
          isDefaultReceiveIdentity: next.isDefaultReceiveIdentity,
          verified: next.verified || current.verified,
          verificationSource: next.verificationSource,
          disabled: false,
          updatedAt: DateTime.now(),
        );
      } else {
        existing.add(next);
      }
    }
    await saveContactEmails(userId, contactId, _normalizeDefaults(existing));
  }

  List<ContactEmailAddress> _normalizeDefaults(
    List<ContactEmailAddress> emails,
  ) {
    var sendDefaultSeen = false;
    var receiveDefaultSeen = false;
    return emails.map((item) {
      var next = item;
      if (next.disabled || !next.canSendToThisAddress) {
        next = next.copyWith(isDefaultSendTarget: false);
      } else if (next.isDefaultSendTarget) {
        if (sendDefaultSeen) {
          next = next.copyWith(isDefaultSendTarget: false);
        } else {
          sendDefaultSeen = true;
        }
      }
      if (next.disabled || !next.canReceiveFromThisAddress) {
        next = next.copyWith(isDefaultReceiveIdentity: false);
      } else if (next.isDefaultReceiveIdentity) {
        if (receiveDefaultSeen) {
          next = next.copyWith(isDefaultReceiveIdentity: false);
        } else {
          receiveDefaultSeen = true;
        }
      }
      return next;
    }).toList(growable: false);
  }
}
