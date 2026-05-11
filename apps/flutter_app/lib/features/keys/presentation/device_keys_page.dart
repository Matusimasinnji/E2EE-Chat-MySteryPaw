import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/platform/platform_info.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/key_backup_models.dart';
import '../data/device_key_repository.dart';
import 'key_backup_helpers.dart';

class DeviceKeysPage extends ConsumerStatefulWidget {
  const DeviceKeysPage({super.key});

  @override
  ConsumerState<DeviceKeysPage> createState() => _DeviceKeysPageState();
}

class _DeviceKeysPageState extends ConsumerState<DeviceKeysPage> {
  bool _busy = false;
  String? _error;
  bool _legacyKeyMigrationHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLegacyKeyMigration();
    });
  }

  Future<void> _checkLegacyKeyMigration() async {
    if (_legacyKeyMigrationHandled) {
      return;
    }
    _legacyKeyMigrationHandled = true;

    try {
      final store = ref.read(identityKeyStoreProvider);
      final legacyKey = await store.detectLegacyKey();
      if (legacyKey == null || !mounted) {
        return;
      }

      // Show migration dialog
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('发现旧版密钥'),
          content: const Text(
              '检测到未绑定账号的设备密钥。请选择如何处理该密钥：'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop('skip'),
              child: const Text('暂不处理'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('delete'),
              child: const Text('删除'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop('bind'),
              child: const Text('绑定到当前账号'),
            ),
          ],
        ),
      );

      if (!mounted) {
        return;
      }

      switch (choice) {
        case 'bind':
          await store.bindLegacyKeyToUser();
          ref.invalidate(identityKeyRecordProvider);
          ref.invalidate(identityKeyringProvider);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已将旧密钥绑定到当前账号')),
            );
          }
        case 'delete':
          await store.deleteLegacyKeyWithoutBinding();
          ref.invalidate(identityKeyRecordProvider);
          ref.invalidate(identityKeyringProvider);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已删除旧密钥')),
            );
          }
        default:
          // Skip - do nothing
          break;
      }
    } catch (e) {
      // Silently handle errors during legacy key detection
      // This might occur if identityKeyStoreProvider throws due to not being logged in
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await action();
      if (mounted) {
        ref.invalidate(identityKeyRecordProvider);
        ref.invalidate(identityKeyringProvider);
      }
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _generate() {
    return _run(() async {
      await ref.read(deviceKeyRepositoryProvider).generateLocalIdentityKey();
    });
  }

  Future<void> _upload() {
    return _run(() async {
      await ref.read(deviceKeyRepositoryProvider).uploadPublicIdentityKey();
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认删除本地设备密钥'),
            content: const Text(
                '删除后旧消息可能无法解密。此操作只删除本地 private key，不会删除服务端 public key 历史。是否继续？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }
    return _run(() async {
      await ref.read(deviceKeyRepositoryProvider).deleteLocalIdentityKey();
    });
  }

  Future<void> _exportBackup() async {
    final backup = await showDialog<KeyBackupExport>(
      context: context,
      builder: (context) => ExportKeyBackupDialog(
        repository: ref.read(deviceKeyRepositoryProvider),
      ),
    );
    if (!mounted || backup == null) {
      return;
    }
    await _showBackupText(backup);
  }

  Future<void> _importBackup({required bool hasExistingKey}) async {
    final imported = await showDialog<IdentityKeyRecord>(
      context: context,
      builder: (context) => ImportKeyBackupDialog(
        repository: ref.read(deviceKeyRepositoryProvider),
        hasExistingKey: hasExistingKey,
      ),
    );
    if (!mounted || imported == null) {
      return;
    }
    ref.invalidate(identityKeyRecordProvider);
    ref.invalidate(identityKeyringProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('导入成功：${imported.fingerprint}')),
    );
  }

  Future<void> _showBackupText(KeyBackupExport backup) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.viewInsetsOf(context).bottom + 16,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '导出成功：${backup.fileName}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  PlatformInfo.isWeb
                      ? 'Web 端密钥备份文件请妥善保存，任何获得备份文件和密码的人都可能恢复你的密钥。'
                      : '请妥善保存密钥备份文本，任何获得备份文件和密码的人都可能恢复你的密钥。',
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(backup.jsonText),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: backup.jsonText),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制加密备份 JSON')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('复制加密备份 JSON'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final record = ref.watch(identityKeyRecordProvider);
    final keyring = ref.watch(identityKeyringProvider);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/chats');
            }
          },
        ),
        title: const Text('Device keys'),
      ),
      body: record.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text(error.toString())),
        data: (key) => _DeviceKeyBody(
          record: key,
          keyring: keyring.valueOrNull ?? (key == null ? const [] : [key]),
          busy: _busy,
          error: _error,
          onGenerate: _generate,
          onUpload: key == null || _busy ? null : _upload,
          onExport: key == null || _busy ? null : _exportBackup,
          onImport:
              _busy ? null : () => _importBackup(hasExistingKey: key != null),
          onDelete: key == null || _busy ? null : _delete,
        ),
      ),
    );
  }
}

class ExportKeyBackupDialog extends StatefulWidget {
  const ExportKeyBackupDialog({
    required this.repository,
    super.key,
  });

  final DeviceKeyRepository repository;

  @override
  State<ExportKeyBackupDialog> createState() => _ExportKeyBackupDialogState();
}

class _ExportKeyBackupDialogState extends State<ExportKeyBackupDialog> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _fileNameController = TextEditingController();
  bool _busy = false;
  String? _error;
  KeyBackupExport? _backup;
  String _exportMode = 'text'; // text, file, qr

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _fileNameController.text = 'e2ee-backup-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    _fileNameController.dispose();
    super.dispose();
  }

  bool get _canExport =>
      !_busy &&
      _passwordController.text.length >= 12 &&
      _passwordController.text == _confirmController.text &&
      _fileNameController.text.trim().isNotEmpty;

  void _updateValidation() {
    setState(() {
      if (_passwordController.text.isEmpty && _confirmController.text.isEmpty) {
        _error = null;
      } else if (_passwordController.text.length < 12) {
        _error = '备份密码至少 12 位';
      } else if (_passwordController.text != _confirmController.text) {
        _error = '两次输入的备份密码不一致';
      } else if (_fileNameController.text.trim().isEmpty) {
        _error = '请输入文件名';
      } else if (!_fileNameController.text.endsWith('.json')) {
        _error = '文件名必须以 .json 结尾';
      } else {
        _error = null;
      }
    });
  }

  Future<void> _generateBackup() async {
    _updateValidation();
    if (!_canExport) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _backup = null;
    });

    try {
      final backup = await widget.repository.exportEncryptedKeyBackup(
        _passwordController.text,
      );
      
      if (!mounted) return;

      // Check if JSON is too large for QR code
      if (backup.jsonText.length > 2953) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('加密备份文件超过 2953 字节，无法转换为二维码。建议使用文件导出方式。'),
            duration: Duration(seconds: 4),
          ),
        );
        setState(() {
          _busy = false;
          _backup = backup;
          _exportMode = 'file';
        });
      } else {
        setState(() {
          _busy = false;
          _backup = backup;
        });
      }
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } on ArgumentError {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '备份密码至少 12 位';
      });
    }
  }

  Future<void> _copyToClipboard() async {
    if (_backup == null) return;
    await Clipboard.setData(ClipboardData(text: _backup!.jsonText));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制加密备份 JSON')),
    );
    Navigator.of(context).pop(_backup);
  }

  Future<void> _downloadFile() async {
    if (_backup == null) return;
    
    setState(() => _busy = true);
    try {
      await KeyBackupFileHelper.saveBackupFile(_backup!, _backup!.jsonText);
      if (!mounted) return;
      Navigator.of(context).pop(_backup);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '保存文件失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final backup = _backup;

    if (backup == null) {
      return AlertDialog(
        title: const Text('导出加密密钥备份'),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('备份密码不会保存。任何获得备份文件和密码的人都可能恢复你的密钥。'),
                const SizedBox(height: 12),
                TextField(
                  controller: _fileNameController,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: '文件名（必须以 .json 结尾）',
                  ),
                  onChanged: (_) => _updateValidation(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _passwordController,
                  enabled: !_busy,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '备份密码（至少 12 位）'),
                  onChanged: (_) => _updateValidation(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _confirmController,
                  enabled: !_busy,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: '确认备份密码'),
                  onChanged: (_) => _updateValidation(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _canExport ? _generateBackup : null,
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('生成备份'),
          ),
        ],
      );
    }

    // Show backup export options
    return AlertDialog(
      title: const Text('导出成功'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '文件：${backup.fileName}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '指纹：${backup.publicFingerprint}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 16),
              Text(
                '选择导出方式：',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 12),
              // Option 1: Copy JSON
              _buildExportOption(
                context,
                title: '复制 JSON',
                subtitle: '复制加密备份文本到剪贴板',
                icon: Icons.copy,
                onTap: () => setState(() => _exportMode = 'text'),
                isSelected: _exportMode == 'text',
              ),
              const SizedBox(height: 8),
              // Option 2: Save file
              if (!PlatformInfo.isWeb)
                _buildExportOption(
                  context,
                  title: '保存文件',
                  subtitle: '保存为 JSON 文件到设备',
                  icon: Icons.save_alt,
                  onTap: () => setState(() => _exportMode = 'file'),
                  isSelected: _exportMode == 'file',
                ),
              if (!PlatformInfo.isWeb) const SizedBox(height: 8),
              // Option 3: QR Code (if not too large)
              if (backup.jsonText.length <= 2953)
                _buildExportOption(
                  context,
                  title: '二维码',
                  subtitle: '生成二维码便于扫描导入',
                  icon: Icons.qr_code,
                  onTap: () => setState(() => _exportMode = 'qr'),
                  isSelected: _exportMode == 'qr',
                ),
              const SizedBox(height: 16),
              // Preview based on selected mode
              if (_exportMode == 'text') ...[
                const Text('备份内容预览：'),
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 150),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: SelectableText(
                        backup.jsonText,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
                ),
              ] else if (_exportMode == 'qr') ...[
                const Text('二维码预览：'),
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: QrImageView(
                      data: backup.jsonText,
                      version: QrVersions.auto,
                      size: 200,
                      errorCorrectionLevel: QrErrorCorrectLevel.H,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () {
            Navigator.of(context).pop();
          },
          child: const Text('取消'),
        ),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _generateBackup,
          icon: const Icon(Icons.refresh),
          label: const Text('重新生成'),
        ),
        if (_exportMode == 'text')
          FilledButton.icon(
            onPressed: _busy ? null : _copyToClipboard,
            icon: const Icon(Icons.copy),
            label: const Text('复制'),
          )
        else if (_exportMode == 'file')
          FilledButton.icon(
            onPressed: _busy ? null : _downloadFile,
            icon: const Icon(Icons.save_alt),
            label: _busy ? const Text('保存中...') : const Text('保存文件'),
          ),
      ],
    );
  }

  Widget _buildExportOption(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
    required bool isSelected,
  }) {
    return Material(
      color: isSelected
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceVariant,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelLarge),
                    Text(subtitle, style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ImportKeyBackupDialog extends StatefulWidget {
  const ImportKeyBackupDialog({
    required this.repository,
    required this.hasExistingKey,
    super.key,
  });

  final DeviceKeyRepository repository;
  final bool hasExistingKey;

  @override
  State<ImportKeyBackupDialog> createState() => _ImportKeyBackupDialogState();
}

class _ImportKeyBackupDialogState extends State<ImportKeyBackupDialog> {
  final _backupController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  String? _error;
  String _importMode = 'text'; // text, file, qr-camera, qr-gallery

  @override
  void dispose() {
    _backupController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _canImport =>
      !_busy &&
      _backupController.text.trim().isNotEmpty &&
      _passwordController.text.isNotEmpty;

  void _onChanged() {
    setState(() => _error = null);
  }

  Future<bool> _confirmOverwrite() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认覆盖本地设备密钥'),
            content: const Text('导入会覆盖当前本地设备密钥，旧消息可能无法解密，是否继续？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('继续导入'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _import() async {
    if (!_canImport) {
      setState(() => _error = '请填写加密备份 JSON 和备份密码');
      return;
    }

    var allowOverwrite = false;
    if (widget.hasExistingKey) {
      allowOverwrite = await _confirmOverwrite();
      if (!mounted) return;
      if (!allowOverwrite) {
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final imported = await widget.repository.importEncryptedKeyBackup(
        backupJson: _backupController.text.trim(),
        password: _passwordController.text,
        allowOverwrite: allowOverwrite,
      );
      if (!mounted) return;
      Navigator.of(context).pop(imported);
    } on KeyBackupPasswordException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '备份密码错误或文件损坏';
      });
    } on KeyBackupFormatException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '备份文件格式无效';
      });
    } on KeyBackupOverwriteRequiredException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '导入前需要确认覆盖当前本地设备密钥';
      });
    } on AppError catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    }
  }

  Future<void> _pickFile() async {
    try {
      final jsonText = await KeyBackupFileHelper.pickBackupJsonFile();
      if (jsonText != null && mounted) {
        setState(() {
          _backupController.text = jsonText;
          _error = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '读取文件失败：$e');
    }
  }

  Future<void> _pickImageFromGallery() async {
    try {
      final image = await KeyBackupFileHelper.pickImageFromGallery();
      if (image != null && mounted) {
        setState(() => _error = null);
        // QR code scanning from image would require image processing
        // This is a placeholder for future enhancement
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('相册二维码识别功能开发中')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '选择图片失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('导入密钥备份'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('选择导入方式：'),
              const SizedBox(height: 12),
              // Import mode selector
              _buildImportModeOption(
                context,
                mode: 'text',
                title: '粘贴 JSON',
                subtitle: '粘贴加密备份文本',
                icon: Icons.paste,
              ),
              const SizedBox(height: 8),
              if (!PlatformInfo.isWeb)
                _buildImportModeOption(
                  context,
                  mode: 'file',
                  title: '选择文件',
                  subtitle: '从文件选择 JSON 备份',
                  icon: Icons.folder_open,
                ),
              if (!PlatformInfo.isWeb) const SizedBox(height: 8),
              if (!PlatformInfo.isWeb)
                _buildImportModeOption(
                  context,
                  mode: 'qr-gallery',
                  title: '相册二维码',
                  subtitle: '从相册选择二维码图片',
                  icon: Icons.image,
                ),
              const SizedBox(height: 16),
              // Input section based on mode
              if (_importMode == 'text') ...[
                const Text('粘贴加密备份 JSON，并输入备份密码。'),
                const SizedBox(height: 12),
                TextField(
                  controller: _backupController,
                  enabled: !_busy,
                  minLines: 5,
                  maxLines: 8,
                  decoration: const InputDecoration(labelText: '加密备份 JSON'),
                  onChanged: (_) => _onChanged(),
                ),
              ] else if (_importMode == 'file') ...[
                const Text('从文件选择 JSON 备份：'),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickFile,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('选择文件'),
                ),
                if (_backupController.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '已选择文件 (${_backupController.text.length} 字符)',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ] else if (_importMode == 'qr-gallery') ...[
                const Text('从相册选择二维码图片：'),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickImageFromGallery,
                  icon: const Icon(Icons.image),
                  label: const Text('从相册选择'),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _passwordController,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: '备份密码'),
                onChanged: (_) => _onChanged(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _canImport ? _import : null,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('导入'),
        ),
      ],
    );
  }

  Widget _buildImportModeOption(
    BuildContext context, {
    required String mode,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _importMode == mode;
    return Material(
      color: isSelected
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceVariant,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: _busy ? null : () => setState(() => _importMode = mode),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelLarge),
                    Text(subtitle, style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              if (isSelected)
                Icon(
                  Icons.check_circle,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceKeyBody extends StatelessWidget {
  const _DeviceKeyBody({
    required this.record,
    required this.keyring,
    required this.busy,
    required this.error,
    required this.onGenerate,
    required this.onUpload,
    required this.onExport,
    required this.onImport,
    required this.onDelete,
  });

  final IdentityKeyRecord? record;
  final List<IdentityKeyRecord> keyring;
  final bool busy;
  final String? error;
  final Future<void> Function() onGenerate;
  final Future<void> Function()? onUpload;
  final Future<void> Function()? onExport;
  final Future<void> Function()? onImport;
  final Future<void> Function()? onDelete;

  @override
  Widget build(BuildContext context) {
    final key = record;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      key == null
                          ? Icons.key_off_outlined
                          : Icons.vpn_key_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        key == null ? '本地设备密钥未生成' : '本地设备密钥已生成',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                if (key != null) ...[
                  const SizedBox(height: 16),
                  _KeyValue(label: 'Active key id', value: key.keyId),
                  const SizedBox(height: 10),
                  _KeyValue(
                    label: 'Active fingerprint',
                    value: key.fingerprint,
                  ),
                  const SizedBox(height: 10),
                  _KeyValue(
                    label: 'Ed25519 public key',
                    value: key.identityPublicKey,
                  ),
                  const SizedBox(height: 10),
                  _KeyValue(
                    label: 'X25519 public key',
                    value: key.encryptionPublicKey,
                  ),
                  const SizedBox(height: 10),
                  _KeyValue(
                    label: 'Worker device',
                    value: key.serverDeviceId ?? '尚未上传 public key',
                  ),
                ],
              ],
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 20),
        if (keyring.isNotEmpty) ...[
          Text(
            '历史密钥版本',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ...keyring.map(
            (item) => Card(
              child: ListTile(
                leading: Icon(
                  item.keyId == key?.keyId
                      ? Icons.check_circle_outline
                      : Icons.history_outlined,
                ),
                title: Text(
                  item.keyId == key?.keyId ? '当前 active key' : '历史 key',
                ),
                subtitle: Text(
                  '${item.fingerprint}\n${DateTime.fromMillisecondsSinceEpoch(item.createdAt)}',
                ),
                isThreeLine: true,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: busy ? null : onGenerate,
          icon: const Icon(Icons.add_moderator_outlined),
          label: Text(key == null ? '生成设备密钥' : '生成/轮换新密钥'),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: onUpload,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('上传设备公钥'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onExport,
          icon: const Icon(Icons.lock_outline),
          label: const Text('导出加密密钥备份'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onImport,
          icon: const Icon(Icons.upload_file_outlined),
          label: const Text('导入密钥备份'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
          label: const Text('删除本地密钥'),
        ),
      ],
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        SelectableText(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}
