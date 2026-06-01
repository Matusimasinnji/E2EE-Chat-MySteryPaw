import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../security/identity_key_manager.dart';
import '../../conversations/data/conversation_cache_repository.dart';
import 'email_account_models.dart';
import 'email_mode_repository.dart';
import 'mail_imap_receive_service.dart';
import 'mail_package_import_store.dart';

class MailAutoScanAccountResult {
  const MailAutoScanAccountResult({
    required this.account,
    this.scanResult,
    this.error,
    this.paused = false,
  });

  final EmailAccount account;
  final MailImapScanResult? scanResult;
  final String? error;
  final bool paused;
}

class MailAutoScanService {
  MailAutoScanService({
    required EmailModeRepository emailRepository,
    required MailPackageImportStore importStore,
    required ConversationCacheRepository conversationCache,
    IdentityKeyManager? identityKeyManager,
    FlutterSecureStorage? storage,
    MailImapTransport? transport,
  })  : _emailRepository = emailRepository,
        _importStore = importStore,
        _conversationCache = conversationCache,
        _identityKeyManager = identityKeyManager ?? IdentityKeyManager(),
        _storage = storage ?? const FlutterSecureStorage(),
        _transport = transport;

  final EmailModeRepository _emailRepository;
  final MailPackageImportStore _importStore;
  final ConversationCacheRepository _conversationCache;
  final IdentityKeyManager _identityKeyManager;
  final FlutterSecureStorage _storage;
  final MailImapTransport? _transport;

  String _lastScanKey(String userId, String accountId) =>
      'emailMode.$userId.autoScan.lastScan.$accountId';

  Future<List<MailAutoScanAccountResult>> scanDueAccounts(String userId) async {
    final accounts = await _emailRepository.listAccounts(userId);
    final results = <MailAutoScanAccountResult>[];
    for (final account in accounts) {
      if (!_isDue(account, await _lastScanAt(userId, account.id))) continue;
      try {
        final scan = await MailImapReceiveService(
          emailRepository: _emailRepository,
          importStore: _importStore,
          conversationCache: _conversationCache,
          identityKeyManager: _identityKeyManager,
          transport: _transport,
        ).scanAccount(
          userId: userId,
          account: account,
          limit: account.autoScanLimit.clamp(1, 200),
        );
        await _storage.write(
          key: _lastScanKey(userId, account.id),
          value: DateTime.now().millisecondsSinceEpoch.toString(),
        );
        await _emailRepository.saveAccount(
          account.copyWith(
            autoScanFailureCount: 0,
            autoScanPausedAt: 0,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        results.add(MailAutoScanAccountResult(
          account: account,
          scanResult: scan,
        ));
      } catch (error) {
        final failed = account.autoScanFailureCount + 1;
        final authenticationFailed = error
            .toString()
            .toLowerCase()
            .contains(RegExp('auth|login|credential|password|535'));
        final pausedAt = authenticationFailed || failed >= 3
            ? DateTime.now().millisecondsSinceEpoch
            : account.autoScanPausedAt;
        await _emailRepository.saveAccount(
          account.copyWith(
            autoScanFailureCount: failed,
            autoScanPausedAt: pausedAt,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            lastImapError: _safeError(error),
            lastError: _safeError(error),
          ),
        );
        results.add(MailAutoScanAccountResult(
          account: account,
          error: _safeError(error),
          paused: pausedAt != null && pausedAt > 0,
        ));
      }
    }
    return results;
  }

  bool _isDue(EmailAccount account, int lastScanAt) {
    if (!account.enabled ||
        !account.role.canReceive ||
        !account.autoScanEnabled ||
        account.autoScanIntervalMinutes <= 0 ||
        (account.autoScanPausedAt ?? 0) > 0) {
      return false;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final backoffMultiplier = account.autoScanFailureCount <= 0
        ? 1
        : (1 << account.autoScanFailureCount.clamp(0, 4));
    final intervalMillis =
        Duration(minutes: account.autoScanIntervalMinutes * backoffMultiplier)
            .inMilliseconds;
    return lastScanAt <= 0 || now - lastScanAt >= intervalMillis;
  }

  Future<int> _lastScanAt(String userId, String accountId) async {
    final raw = await _storage.read(key: _lastScanKey(userId, accountId));
    return int.tryParse(raw ?? '') ?? 0;
  }

  String _safeError(Object error) {
    final text = error.toString();
    if (text.length <= 240) return text;
    return '${text.substring(0, 240)}...';
  }
}
