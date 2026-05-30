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

class EmailModeRepository {
  EmailModeRepository({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _accountsKey(String userId) => 'emailMode.$userId.accounts';
  String _recipientsKey(String userId) => 'emailMode.$userId.recipients';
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
    if (index >= 0) {
      final previous = accounts[index];
      if (previous.credentialRef != account.credentialRef) {
        await deleteCredential(previous.credentialRef);
      }
      accounts[index] = account;
    } else {
      accounts.add(account);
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
    String? lastError,
  }) {
    return saveAccount(
      account.copyWith(
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        lastSendSuccessAt: lastSendSuccessAt,
        lastReceiveSuccessAt: lastReceiveSuccessAt,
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
}
