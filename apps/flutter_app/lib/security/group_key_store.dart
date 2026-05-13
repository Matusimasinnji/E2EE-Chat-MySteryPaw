import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'identity_key_manager.dart';

class GroupKeyRecord {
  const GroupKeyRecord({
    required this.conversationId,
    required this.keyVersion,
    required this.keyBytes,
    required this.createdAt,
  });

  final String conversationId;
  final int keyVersion;
  final String keyBytes;
  final int createdAt;

  Map<String, dynamic> toJson() => {
        'conversationId': conversationId,
        'keyVersion': keyVersion,
        'keyBytes': keyBytes,
        'createdAt': createdAt,
      };

  static GroupKeyRecord? fromJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final conversationId = decoded['conversationId']?.toString();
      final keyVersion = int.tryParse(decoded['keyVersion'].toString());
      final keyBytes = decoded['keyBytes']?.toString();
      final createdAt = int.tryParse(decoded['createdAt'].toString());
      if (conversationId == null ||
          conversationId.isEmpty ||
          keyVersion == null ||
          keyBytes == null ||
          keyBytes.isEmpty ||
          createdAt == null) {
        return null;
      }
      return GroupKeyRecord(
        conversationId: conversationId,
        keyVersion: keyVersion,
        keyBytes: keyBytes,
        createdAt: createdAt,
      );
    } catch (_) {
      return null;
    }
  }
}

abstract class GroupKeyStore {
  Future<void> write(GroupKeyRecord record);

  Future<GroupKeyRecord?> read({
    required String conversationId,
    required int keyVersion,
  });

  Future<void> deleteConversation(String conversationId);
}

class _FlutterSecureStorageAdapter implements SimpleSecureStorage {
  _FlutterSecureStorageAdapter(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<bool> containsKey({required String key}) {
    return _storage.containsKey(key: key);
  }

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<Map<String, String>> readAll() => _storage.readAll();

  @override
  Future<void> write({required String key, required String value}) {
    return _storage.write(key: key, value: value);
  }
}

class SecureGroupKeyStore implements GroupKeyStore {
  SecureGroupKeyStore({
    required String userId,
    FlutterSecureStorage? storage,
    SimpleSecureStorage? simpleStorage,
  })  : _userId = userId,
        _storage = simpleStorage ??
            _FlutterSecureStorageAdapter(
              storage ?? const FlutterSecureStorage(),
            );

  final String _userId;
  final SimpleSecureStorage _storage;

  @override
  Future<void> write(GroupKeyRecord record) async {
    await _storage.write(
      key: _entryKey(record.conversationId, record.keyVersion),
      value: jsonEncode(record.toJson()),
    );
    await _addVersion(record.conversationId, record.keyVersion);
  }

  @override
  Future<GroupKeyRecord?> read({
    required String conversationId,
    required int keyVersion,
  }) async {
    final raw = await _storage.read(key: _entryKey(conversationId, keyVersion));
    return raw == null ? null : GroupKeyRecord.fromJson(raw);
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    final versions = await _readVersions(conversationId);
    for (final version in versions) {
      await _storage.delete(key: _entryKey(conversationId, version));
    }
    await _storage.delete(key: _indexKey(conversationId));
  }

  Future<List<int>> _readVersions(String conversationId) async {
    final raw = await _storage.read(key: _indexKey(conversationId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((item) => int.tryParse(item.toString()))
            .whereType<int>()
            .toList(growable: false);
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _addVersion(String conversationId, int keyVersion) async {
    final versions = await _readVersions(conversationId);
    final next = <int>{...versions, keyVersion}.toList()..sort();
    await _storage.write(
      key: _indexKey(conversationId),
      value: jsonEncode(next),
    );
  }

  String _entryKey(String conversationId, int keyVersion) {
    return 'e2ee.user.$_userId.group.$conversationId.key.$keyVersion';
  }

  String _indexKey(String conversationId) {
    return 'e2ee.user.$_userId.group.$conversationId.index';
  }
}
