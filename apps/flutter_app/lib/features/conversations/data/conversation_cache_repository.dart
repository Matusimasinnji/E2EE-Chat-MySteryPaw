import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/sync/sync_settings.dart';
import 'conversation_dtos.dart';

final conversationCacheRepositoryProvider =
    Provider<ConversationCacheRepository>((ref) {
  return ConversationCacheRepository();
});

class ConversationCacheStorageStats {
  const ConversationCacheStorageStats({
    required this.conversationListBytes,
    required this.encryptedMessageBytes,
    required this.plaintextMessageBytes,
    required this.attachmentBytes,
    required this.hiddenConversationBytes,
  });

  final int conversationListBytes;
  final int encryptedMessageBytes;
  final int plaintextMessageBytes;
  final int attachmentBytes;
  final int hiddenConversationBytes;

  int get total =>
      conversationListBytes +
      encryptedMessageBytes +
      plaintextMessageBytes +
      attachmentBytes +
      hiddenConversationBytes;
}

class ConversationCacheRepository {
  ConversationCacheRepository({
    FlutterSecureStorage? storage,
    SyncSettingsRepository? settingsRepository,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _settingsRepository = settingsRepository ??
            SyncSettingsRepository(store: SecureSyncSettingsStore());

  final FlutterSecureStorage _storage;
  final SyncSettingsRepository _settingsRepository;
  final Map<String, Map<String, String>> _sessionPlaintext = {};

  String _conversationsKey(String userId) => 'chatCache.$userId.conversations';
  String _messagesKey(String userId, String conversationId) =>
      'chatCache.$userId.messages.$conversationId';
  String _hiddenKey(String userId) => 'chatCache.$userId.hiddenConversations';
  String _plaintextKey(String userId, String conversationId) =>
      'chatCache.$userId.plaintext.$conversationId';
  String _attachmentKey(String userId, String attachmentId) =>
      'chatCache.$userId.attachment.$attachmentId';

  Future<List<ConversationSummary>> readConversations(String userId) async {
    final raw = await _storage.read(key: _conversationsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final hidden = await hiddenConversationIds(userId);
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ConversationSummary.fromJson)
        .where((item) => !hidden.contains(item.id))
        .toList(growable: false);
  }

  Future<void> writeConversations(
    String userId,
    List<ConversationSummary> conversations,
  ) async {
    final hidden = await hiddenConversationIds(userId);
    await _storage.write(
      key: _conversationsKey(userId),
      value: jsonEncode(
        conversations
            .where((item) => !hidden.contains(item.id))
            .map((item) => item.toJson())
            .toList(),
      ),
    );
  }

  Future<List<CiphertextMessage>> readMessages(
    String userId,
    String conversationId,
  ) async {
    final raw = await _storage.read(key: _messagesKey(userId, conversationId));
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final messages = decoded
        .whereType<Map<String, dynamic>>()
        .map(CiphertextMessage.fromJson)
        .toList(growable: false);
    return messages..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  Future<void> writeMessages(
    String userId,
    String conversationId,
    List<CiphertextMessage> messages,
  ) {
    final sorted = messages.toList(growable: false)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return _storage.write(
      key: _messagesKey(userId, conversationId),
      value: jsonEncode(sorted.map((item) => item.toJson()).toList()),
    );
  }

  Future<Map<String, Map<String, Object?>>> _readPlaintextEntries(
    String userId,
    String conversationId,
  ) async {
    final raw = await _storage.read(key: _plaintextKey(userId, conversationId));
    if (raw == null || raw.isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return const {};
    return decoded.map((key, value) {
      if (value is Map<String, dynamic>) {
        return MapEntry(key, Map<String, Object?>.from(value));
      }
      return MapEntry(key, <String, Object?>{
        'text': value.toString(),
        'writtenAt': 0,
      });
    });
  }

  Future<Map<String, String>> readPlaintextIndex(
    String userId,
    String conversationId,
  ) async {
    final entries = await _readPlaintextEntries(userId, conversationId);
    final result = <String, String>{};
    for (final entry in entries.entries) {
      final text = entry.value['text']?.toString();
      if (text != null) {
        result[entry.key] = text;
      }
    }
    return result;
  }

  Future<String?> readPlaintext(
    String userId,
    String conversationId,
    String messageId,
  ) async {
    final settings = await _settingsRepository.load();
    final sessionKey = '$userId:$conversationId';
    if (settings.plaintextCacheMode == PlaintextCacheMode.session) {
      return _sessionPlaintext[sessionKey]?[messageId];
    }
    if (settings.plaintextCacheMode == PlaintextCacheMode.none) {
      return null;
    }
    final index = Map<String, Map<String, Object?>>.of(
      await _readPlaintextEntries(userId, conversationId),
    );
    final entry = index[messageId];
    final writtenAt = int.tryParse(entry?['writtenAt']?.toString() ?? '') ?? 0;
    if (entry == null ||
        writtenAt <= 0 ||
        DateTime.now().millisecondsSinceEpoch - writtenAt >
            const Duration(minutes: 15).inMilliseconds) {
      index.remove(messageId);
      await _storage.write(
        key: _plaintextKey(userId, conversationId),
        value: jsonEncode(index),
      );
      return null;
    }
    return entry['text']?.toString();
  }

  Future<void> writePlaintext(
    String userId,
    String conversationId,
    String messageId,
    String plaintext,
  ) async {
    final settings = await _settingsRepository.load();
    final sessionKey = '$userId:$conversationId';
    if (settings.plaintextCacheMode == PlaintextCacheMode.none) {
      return;
    }
    if (settings.plaintextCacheMode == PlaintextCacheMode.session) {
      (_sessionPlaintext[sessionKey] ??= {})[messageId] = plaintext;
      return;
    }
    final index = Map<String, Map<String, Object?>>.of(
      await _readPlaintextEntries(userId, conversationId),
    );
    index[messageId] = {
      'text': plaintext,
      'writtenAt': DateTime.now().millisecondsSinceEpoch,
    };
    await _storage.write(
      key: _plaintextKey(userId, conversationId),
      value: jsonEncode(index),
    );
  }

  Future<void> removePlaintext(
    String userId,
    String conversationId,
    String messageId,
  ) async {
    _sessionPlaintext['$userId:$conversationId']?.remove(messageId);
    final index = Map<String, Map<String, Object?>>.of(
      await _readPlaintextEntries(userId, conversationId),
    );
    index.remove(messageId);
    await _storage.write(
      key: _plaintextKey(userId, conversationId),
      value: jsonEncode(index),
    );
  }

  Future<List<int>?> readAttachmentBytes(
    String userId,
    String attachmentId,
  ) async {
    final raw = await _storage.read(key: _attachmentKey(userId, attachmentId));
    if (raw == null || raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeAttachmentBytes(
    String userId,
    String attachmentId,
    List<int> bytes,
  ) {
    return _storage.write(
      key: _attachmentKey(userId, attachmentId),
      value: base64Encode(bytes),
    );
  }

  Future<ConversationCacheStorageStats> storageStats(String userId) async {
    final all = await _storage.readAll();
    final conversationsRaw = all[_conversationsKey(userId)] ?? '';
    final hiddenRaw = all[_hiddenKey(userId)] ?? '';
    final messagesPrefix = 'chatCache.$userId.messages.';
    final plaintextPrefix = 'chatCache.$userId.plaintext.';
    final attachmentPrefix = 'chatCache.$userId.attachment.';
    var encryptedBytes = 0;
    var plaintextBytes = 0;
    var attachmentBytes = 0;
    for (final entry in all.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key.startsWith(messagesPrefix)) {
        encryptedBytes += utf8.encode(value).length;
      } else if (key.startsWith(plaintextPrefix)) {
        plaintextBytes += utf8.encode(value).length;
      } else if (key.startsWith(attachmentPrefix)) {
        try {
          attachmentBytes += base64Decode(value).length;
        } catch (_) {
          attachmentBytes += utf8.encode(value).length;
        }
      }
    }
    return ConversationCacheStorageStats(
      conversationListBytes: utf8.encode(conversationsRaw).length,
      encryptedMessageBytes: encryptedBytes,
      plaintextMessageBytes: plaintextBytes,
      attachmentBytes: attachmentBytes,
      hiddenConversationBytes: utf8.encode(hiddenRaw).length,
    );
  }

  Future<void> clearPlaintextCaches(String userId) async {
    final all = await _storage.readAll();
    final prefix = 'chatCache.$userId.plaintext.';
    for (final key in all.keys.where((key) => key.startsWith(prefix))) {
      await _storage.delete(key: key);
    }
    _sessionPlaintext.removeWhere((key, _) => key.startsWith('$userId:'));
  }

  Future<void> clearAttachmentBytes(String userId) async {
    final all = await _storage.readAll();
    final prefix = 'chatCache.$userId.attachment.';
    for (final key in all.keys.where((key) => key.startsWith(prefix))) {
      await _storage.delete(key: key);
    }
  }

  Future<void> clearMessageCaches(String userId) async {
    final all = await _storage.readAll();
    final prefix = 'chatCache.$userId.messages.';
    for (final key in all.keys.where((key) => key.startsWith(prefix))) {
      await _storage.delete(key: key);
    }
  }

  Future<Set<String>> hiddenConversationIds(String userId) async {
    final raw = await _storage.read(key: _hiddenKey(userId));
    if (raw == null || raw.isEmpty) return <String>{};
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <String>{};
    return decoded.map((item) => item.toString()).toSet();
  }

  Future<void> hideConversation(String userId, String conversationId) async {
    final hidden = await hiddenConversationIds(userId);
    hidden.add(conversationId);
    await _storage.write(
      key: _hiddenKey(userId),
      value: jsonEncode(hidden.toList()),
    );
    await _storage.delete(key: _messagesKey(userId, conversationId));
    await _storage.delete(key: _plaintextKey(userId, conversationId));
    _sessionPlaintext.remove('$userId:$conversationId');
  }

  Future<void> clearAll(String userId) async {
    final conversations = await readConversations(userId);
    for (final conversation in conversations) {
      await _storage.delete(key: _messagesKey(userId, conversation.id));
      await _storage.delete(key: _plaintextKey(userId, conversation.id));
      _sessionPlaintext.remove('$userId:${conversation.id}');
    }
    await _storage.delete(key: _conversationsKey(userId));
    await _storage.delete(key: _hiddenKey(userId));
    await clearAttachmentBytes(userId);
  }
}
