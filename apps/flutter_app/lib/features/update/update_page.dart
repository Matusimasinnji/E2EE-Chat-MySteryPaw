import 'dart:io';
import 'package:flutter/material.dart';

import 'update_service.dart';

class UpdatePage extends StatefulWidget {
  const UpdatePage({super.key});

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  final _service = UpdateService();
  final _manifestController =
      TextEditingController(text: 'https://example.com/app/latest.json');

  Map<String, dynamic>? _remoteInfo;
  String? _status;
  double _progress = 0.0;
  List<Map<String, dynamic>> _cached = [];

  @override
  void initState() {
    super.initState();
    _reloadCache();
  }

  Future<void> _reloadCache() async {
    final list = await _service.listCachedApks();
    setState(() => _cached = list);
  }

  Future<void> _check() async {
    setState(() {
      _status = '检查中...';
      _remoteInfo = null;
    });
    final uri = Uri.tryParse(_manifestController.text.trim());
    if (uri == null) {
      setState(() => _status = '无效的 manifest URL');
      return;
    }
    final info = await _service.checkRemoteUpdate(uri);
    if (info == null) {
      setState(() => _status = '未能获取更新信息');
      return;
    }
    setState(() {
      _remoteInfo = info;
      _status = '发现版本 ${info['version']}';
    });
  }

  Future<void> _downloadAndInstall() async {
    if (_remoteInfo == null) return;
    final url = _remoteInfo!['url'] as String?;
    final ver = _remoteInfo!['version']?.toString() ??
        DateTime.now().millisecondsSinceEpoch.toString();
    if (url == null) return;
    setState(() {
      _status = '下载中...';
      _progress = 0;
    });
    try {
      final file = await _service.downloadApk(url, ver, onProgress: (r, t) {
        if (t > 0) {
          setState(() => _progress = r / t);
        }
      });
      setState(() => _status = '下载完成：${file.path}');
      await _reloadCache();
      await _service.installApk(file.path);
    } catch (e) {
      setState(() => _status = '下载或安装失败：$e');
    }
  }

  Future<void> _installIfExists() async {
    if (_remoteInfo == null) return;
    final ver = _remoteInfo!['version']?.toString();
    if (ver == null) return;
    final has = await _service.hasDownloadedVersion(ver);
    if (!has) {
      setState(() => _status = '本地没有该版本安装包');
      return;
    }
    final dir = (await _service.listCachedApks())
        .firstWhere((e) => e['name'].toString().contains(ver.toString()));
    final path = dir['path'] as String;
    await _service.installApk(path);
  }

  Future<void> _clearCache() async {
    setState(() => _status = '清理中...');
    final freed = await _service.clearCache();
    setState(
        () => _status = '已清理 ${(freed / (1024 * 1024)).toStringAsFixed(2)} MB');
    await _reloadCache();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('检查更新')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _manifestController,
              decoration: const InputDecoration(labelText: 'Manifest URL'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton(onPressed: _check, child: const Text('检查更新')),
                const SizedBox(width: 8),
                ElevatedButton(
                    onPressed: _downloadAndInstall, child: const Text('下载并安装')),
                const SizedBox(width: 8),
                ElevatedButton(
                    onPressed: _installIfExists,
                    child: const Text('直接安装(若已下载)')),
              ],
            ),
            const SizedBox(height: 12),
            if (_remoteInfo != null) ...[
              Text('版本: ${_remoteInfo!['version']}'),
              if (_remoteInfo!['size'] != null)
                Text('大小: ${_remoteInfo!['size']}'),
              const SizedBox(height: 8),
            ],
            if (_progress > 0 && _progress < 1)
              LinearProgressIndicator(value: _progress),
            const SizedBox(height: 8),
            Text(_status ?? ''),
            const SizedBox(height: 16),
            const Text('本地缓存安装包：'),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: _cached.length,
                itemBuilder: (context, index) {
                  final item = _cached[index];
                  return ListTile(
                    title: Text(item['name'] ?? ''),
                    subtitle: Text('${(item['size'] as int) ~/ 1024} KB'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            try {
                              await File(item['path']).delete();
                              await _reloadCache();
                              setState(() => _status = '删除 ${item['name']}');
                            } catch (e) {
                              setState(() => _status = '删除失败');
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.file_open_outlined),
                          onPressed: () async {
                            await _service.installApk(item['path']);
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            ElevatedButton(onPressed: _clearCache, child: const Text('清理缓存')),
          ],
        ),
      ),
    );
  }
}
