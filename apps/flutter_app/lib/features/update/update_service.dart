import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class UpdateService {
  final Dio _dio = Dio();
  static const MethodChannel _channel = MethodChannel('e2ee/update');

  Future<Directory> _updatesDir() async {
    final base = await getApplicationSupportDirectory();
    final updates = Directory(p.join(base.path, 'updates'));
    if (!await updates.exists()) await updates.create(recursive: true);
    return updates;
  }

  /// Expect server JSON: {"version":"1.2.3","url":"https://.../app.apk","sha256":"...","size":12345}
  Future<Map<String, dynamic>?> checkRemoteUpdate(Uri manifestUrl) async {
    try {
      final resp = await _dio.getUri(manifestUrl);
      if (resp.statusCode == 200) {
        if (resp.data is Map) {
          return Map<String, dynamic>.from(resp.data as Map);
        }
        if (resp.data is String) {
          return jsonDecode(resp.data as String) as Map<String, dynamic>;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<File> downloadApk(String url, String version,
      {void Function(int received, int total)? onProgress}) async {
    final dir = await _updatesDir();
    final filename = 'app-$version.apk';
    final savePath = p.join(dir.path, filename);
    await _dio.download(
      url,
      savePath,
      onReceiveProgress: onProgress,
      options: Options(receiveTimeout: Duration.zero),
    );
    return File(savePath);
  }

  Future<bool> hasDownloadedVersion(String version) async {
    final dir = await _updatesDir();
    final file = File(p.join(dir.path, 'app-$version.apk'));
    return file.exists();
  }

  Future<void> installApk(String filePath) async {
    await _channel.invokeMethod('installApk', {'filePath': filePath});
  }

  Future<int> clearCache() async {
    final dir = await _updatesDir();
    if (!await dir.exists()) return 0;
    int freed = 0;
    final items = dir.listSync(recursive: true);
    for (final entity in items) {
      if (entity is File) {
        try {
          freed += await entity.length();
          await entity.delete();
        } catch (_) {}
      }
    }
    return freed;
  }

  Future<List<Map<String, dynamic>>> listCachedApks() async {
    final dir = await _updatesDir();
    if (!await dir.exists()) return [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.apk'))
        .toList();
    return files
        .map((f) => {
              'path': f.path,
              'size': f.lengthSync(),
              'name': p.basename(f.path),
            })
        .toList();
  }
}
