import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_version.dart';
import '../../../config/update_config.dart';
import '../../../core/network/dio_factory.dart';
import 'widgets/settings_group.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _checkForUpdates(BuildContext context, WidgetRef ref) async {
    var latestVersion = appVersion;
    var downloadUrl = UpdateConfig.apkDownloadUrl;
    var fileName = _fileNameFromUrl(downloadUrl);
    var notes = '';
    var expectedSha256 = '';

    try {
      if (UpdateConfig.manifestUrl.isNotEmpty) {
        _requireHttps(UpdateConfig.manifestUrl);
        final response =
            await ref.read(dioProvider).get<Object?>(UpdateConfig.manifestUrl);
        final data = response.data;
        if (data is Map<String, dynamic>) {
          if (!await _verifyUpdateManifest(data)) {
            throw const FormatException('更新清单签名无效。');
          }
          latestVersion = data['latestVersion']?.toString() ??
              data['version']?.toString() ??
              latestVersion;
          downloadUrl = data['apkUrl']?.toString() ??
              data['downloadUrl']?.toString() ??
              downloadUrl;
          fileName =
              data['fileName']?.toString() ?? _fileNameFromUrl(downloadUrl);
          notes = data['notes']?.toString() ?? '';
          expectedSha256 = data['sha256']?.toString() ?? '';
        }
      }
      _requireHttps(downloadUrl);
      if (expectedSha256.isEmpty) {
        throw const FormatException('更新清单缺少 SHA-256 校验值。');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('检查更新失败，请稍后重试')),
        );
      }
      return;
    }

    if (!context.mounted) return;

    final comparisonSource =
        _versionParts(fileName).isNotEmpty ? fileName : latestVersion;
    if (_compareVersionLike(comparisonSource, appVersion) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前已经是最新版本')),
      );
      return;
    }

    final shouldDownload = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('发现新版本'),
        content: SelectableText(
          [
            '当前版本：$appVersion',
            '最新版本：$latestVersion',
            if (fileName.isNotEmpty) '安装包：$fileName',
            if (notes.isNotEmpty) '更新说明：$notes',
            '下载地址：$downloadUrl',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('暂不下载'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.download),
            label: const Text('下载更新'),
          ),
        ],
      ),
    );

    if (shouldDownload == true && context.mounted) {
      await _downloadUpdateApk(
        context,
        ref,
        downloadUrl,
        fileName,
        expectedSha256,
      );
    }
  }

  Future<void> _downloadUpdateApk(
    BuildContext context,
    WidgetRef ref,
    String downloadUrl,
    String fileName,
    String expectedSha256,
  ) async {
    final apkName = fileName.trim().isEmpty ? 'nikua-update.apk' : fileName;
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('正在下载安装包')),
      );

      final response = await ref.read(dioProvider).get<List<int>>(
            downloadUrl,
            options: Options(responseType: ResponseType.bytes),
          );
      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const FormatException('安装包下载内容为空。');
      }

      final actualSha256 = sha256
          .convert(data)
          .bytes
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      if (actualSha256.toLowerCase() != expectedSha256.toLowerCase()) {
        throw const FormatException('安装包 SHA-256 校验失败。');
      }

      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '保存更新安装包',
        fileName: apkName,
        bytes: Uint8List.fromList(data),
      );
      if (!context.mounted) return;

      if (savedPath == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已取消保存更新安装包')),
        );
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('安装包已保存，请从系统文件管理器中安装')),
      );
    } on FormatException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('下载失败')),
      );
    }
  }

  Future<bool> _verifyUpdateManifest(Map<String, dynamic> manifest) async {
    final publicKey = UpdateConfig.manifestPublicKey;
    final signatureText = manifest['signature']?.toString();
    if (publicKey.isEmpty || signatureText == null || signatureText.isEmpty) {
      return false;
    }

    final latestVersion = manifest['latestVersion']?.toString() ??
        manifest['version']?.toString() ??
        '';
    final apkUrl = manifest['apkUrl']?.toString() ??
        manifest['downloadUrl']?.toString() ??
        '';
    final sha = manifest['sha256']?.toString() ?? '';
    final payload = manifest['signaturePayload']?.toString() ??
        '$latestVersion\n$apkUrl\n$sha';
    final encodedKey = publicKey.startsWith('ed25519:')
        ? publicKey.substring('ed25519:'.length)
        : publicKey;

    try {
      return Ed25519().verify(
        utf8.encode(payload),
        signature: Signature(
          base64Url.decode(base64Url.normalize(signatureText)),
          publicKey: SimplePublicKey(
            base64Url.decode(base64Url.normalize(encodedKey)),
            type: KeyPairType.ed25519,
          ),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  void _requireHttps(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('更新下载必须使用 HTTPS。');
    }
  }

  String _fileNameFromUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.pathSegments.isEmpty) return '';
    return Uri.decodeComponent(parsed.pathSegments.last);
  }

  int _compareVersionLike(String latest, String current) {
    final latestParts = _versionParts(latest);
    final currentParts = _versionParts(current);
    final maxLength = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (var index = 0; index < maxLength; index += 1) {
      final left = index < latestParts.length ? latestParts[index] : 0;
      final right = index < currentParts.length ? currentParts[index] : 0;
      if (left != right) return left.compareTo(right);
    }
    return 0;
  }

  List<int> _versionParts(String value) {
    return RegExp(r'\d+')
        .allMatches(value)
        .map((match) => int.tryParse(match.group(0) ?? '') ?? 0)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/me');
            }
          },
        ),
        title: const Text('高级设置'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsGroup(
            title: '',
            children: [
              const SettingsRow(
                title: '当前版本',
                subtitle: appVersion,
                leading: Icon(Icons.info_outline),
              ),
              SettingsRow(
                title: '检查更新',
                subtitle: '校验更新清单签名并下载安装包',
                leading: const Icon(Icons.system_update_alt),
                onTap: () => _checkForUpdates(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
