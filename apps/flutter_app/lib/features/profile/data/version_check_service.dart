import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

class VersionInfo {
  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String? sha256;
  final String releaseNotes;

  VersionInfo({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    this.sha256,
    required this.releaseNotes,
  });

  factory VersionInfo.fromJson(Map<String, dynamic> json) {
    return VersionInfo(
      versionName: json['versionName'] as String? ?? '',
      versionCode: json['versionCode'] as int? ?? 0,
      apkUrl: json['apkUrl'] as String? ?? '',
      sha256: json['sha256'] as String?,
      releaseNotes: json['releaseNotes'] as String? ?? '',
    );
  }
}

class VersionCheckService {
  final Dio _dio;

  VersionCheckService(this._dio);

  Future<VersionInfo?> checkLatestVersion() async {
    try {
      const url = 'https://downloads.mysterypaw.dpdns.org/latest.json';
      final response = await _dio.get(url);

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        return VersionInfo.fromJson(response.data as Map<String, dynamic>);
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  /// 比较版本号，如果有新版本返回 true
  /// currentVersion 格式: "0.8.1+1" 或 "0.8.1"
  /// 其中 + 后面的是 build 号，不参与版本比较
  static bool hasNewVersion({
    required String currentVersion,
    required VersionInfo latestInfo,
  }) {
    final currentParts =
        currentVersion.split('+')[0].split('.').map(int.tryParse).toList();

    final latestParts =
        latestInfo.versionName.split('.').map(int.tryParse).toList();

    for (int i = 0;
        i < 3 && i < currentParts.length && i < latestParts.length;
        i++) {
      final current = currentParts[i] ?? 0;
      final latest = latestParts[i] ?? 0;

      if (latest > current) {
        return true;
      } else if (latest < current) {
        return false;
      }
    }

    return false;
  }

  /// 下载 APK 文件
  /// 返回下载文件的路径，如果下载失败返回 null
  /// onProgress 用于监听下载进度，参数为：已下载字节数、总字节数
  Future<String?> downloadApk({
    required String apkUrl,
    required void Function(int received, int total)? onProgress,
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final fileName = 'update_${DateTime.now().millisecondsSinceEpoch}.apk';
      final filePath = File('${tempDir.path}/$fileName');

      await _dio.download(
        apkUrl,
        filePath.path,
        onReceiveProgress: (received, total) {
          onProgress?.call(received, total);
        },
      );

      return filePath.path;
    } catch (e) {
      return null;
    }
  }
}
