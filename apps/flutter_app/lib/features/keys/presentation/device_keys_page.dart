// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/auth/session_controller.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/platform/platform_info.dart';
import '../../../security/identity_key_manager.dart';
import '../../../security/key_backup_models.dart';
import '../../mailbox/data/mailbox_package.dart';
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
  static final Set<String> _legacyMigrationHandledForUser = {};
  static const _backupQrErrorCorrectionLevel = QrErrorCorrectLevel.M;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkLegacyKeyMigration();
    });
  }

  Future<void> _checkLegacyKeyMigration() async {
    final session = ref.read(sessionControllerProvider);
    final userId = session.user?.id;
    if (userId == null || _legacyMigrationHandledForUser.contains(userId)) {
      return;
    }

    final store = ref.read(identityKeyStoreProvider);
    try {
      final currentUserKey = await store.read();
      if (currentUserKey != null) {
        _legacyMigrationHandledForUser.add(userId);
        return;
      }

      final legacyKey = await store.detectLegacyKey();
      if (legacyKey == null || !mounted) {
        _legacyMigrationHandledForUser.add(userId);
        return;
      }

      // Show migration dialog only when there is a legacy key and no current user key.
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('发现旧版密钥'),
          content: const Text('检测到当前账号可能关联的旧版本地设备密钥。请选择要执行的操作：'),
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

      _legacyMigrationHandledForUser.add(userId);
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
          break;
        case 'delete':
          await store.deleteLegacyKeyWithoutBinding();
          ref.invalidate(identityKeyRecordProvider);
          ref.invalidate(identityKeyringProvider);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('已删除旧密钥')),
            );
          }
          break;
        default:
          // Skip - do nothing
          break;
      }
    } catch (e) {
      _legacyMigrationHandledForUser.add(userId);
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
      final repository = ref.read(deviceKeyRepositoryProvider);
      await repository.generateLocalIdentityKey();
      await repository.uploadPublicIdentityKey();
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
    final backup = await showModalBottomSheet<KeyBackupExport>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => ExportKeyBackupDialog(
        repository: ref.read(deviceKeyRepositoryProvider),
      ),
    );
    if (!mounted || backup == null) {
      return;
    }
    await _showBackupActions(backup);
  }

  Future<void> _exportPublicKey(IdentityKeyRecord record) async {
    final user = ref.read(sessionControllerProvider).user;
    if (user == null) return;
    final packageText =
        ref.read(mailboxPackageServiceProvider).buildPublicKeyPackage(
              user: user,
              record: record,
            );
    if (!mounted) return;
    await _showPublicKeyExportSheet(record, packageText);
  }

  Future<void> _showPublicKeyExportSheet(
    IdentityKeyRecord record,
    String packageText,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        var showQr = false;
        return StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '导出公钥包',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text('指纹：${record.fingerprint}'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: packageText),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('公钥包已复制')),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_outlined),
                        label: const Text('复制公钥'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => setSheetState(() => showQr = !showQr),
                        icon: const Icon(Icons.qr_code_2_outlined),
                        label: const Text('二维码'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: PlatformInfo.isWeb
                      ? null
                      : () => _sharePublicKeyPackage(record, packageText),
                  icon: const Icon(Icons.ios_share_outlined),
                  label: const Text('导出文件'),
                ),
                if (showQr) ...[
                  const SizedBox(height: 14),
                  Center(
                    child: QrImageView(
                      data: packageText,
                      version: QrVersions.auto,
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: SingleChildScrollView(
                    child: SelectableText(packageText),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _sharePublicKeyPackage(
    IdentityKeyRecord record,
    String packageText,
  ) async {
    final fileName =
        'mailbox-public-key-${record.keyId}${MailboxPackageService.publicKeyPackageExtension}';
    await Share.shareXFiles(
      [
        XFile.fromData(
          utf8.encode(packageText),
          mimeType: 'application/json',
          name: fileName,
        ),
      ],
      subject: '邮箱公钥包',
    );
  }

  Future<void> _importBackup({required bool hasExistingKey}) async {
    final imported = await showModalBottomSheet<IdentityKeyRecord>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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

  Future<void> _showBackupActions(KeyBackupExport backup) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        String action = 'copy';
        final dataLength = backup.jsonText.length;
        final canQr = true;
        final qrWarning = dataLength > 2953;
        bool showQr = false;
        String? error;

        return StatefulBuilder(
          builder: (context, setState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 12,
                bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 120),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '导出成功',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text('文件：${backup.fileName}'),
                  const SizedBox(height: 4),
                  Text('指纹：${backup.publicFingerprint}',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 16),
                  Text('请选择导出方式', style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 12),
                  RadioListTile<String>(
                    value: 'copy',
                    groupValue: action,
                    title: const Text('复制 JSON'),
                    subtitle: const Text('复制加密备份到剪贴板'),
                    onChanged: (value) => setState(() {
                      action = value!;
                      error = null;
                    }),
                  ),
                  if (!PlatformInfo.isWeb)
                    RadioListTile<String>(
                      value: 'file',
                      groupValue: action,
                      title: const Text('保存文件'),
                      subtitle: const Text('保存备份为 JSON 文件'),
                      onChanged: (value) => setState(() {
                        action = value!;
                        error = null;
                      }),
                    ),
                  if (canQr)
                    RadioListTile<String>(
                      value: 'qr',
                      groupValue: action,
                      title: const Text('二维码'),
                      subtitle: const Text('生成二维码用于扫码导入'),
                      onChanged: (value) => setState(() {
                        action = value!;
                        error = null;
                      }),
                    ),
                  if (qrWarning && action == 'qr') ...[
                    const Text(
                      '备份数据较大，二维码可能需要更长时间识别。推荐先保存为文件或复制 JSON。',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (action == 'qr') ...[
                    if (!showQr) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          '点击“下一步”后展示二维码，建议用另一台设备扫码导入。',
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      const SizedBox(height: 8),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: _backupQrImage(backup.jsonText, 200),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _showFullScreenQr(backup),
                              icon: const Icon(Icons.fullscreen),
                              label: const Text('全屏查看'),
                            ),
                          ),
                          if (!PlatformInfo.isWeb) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _saveQrToGallery(backup),
                                icon: const Icon(Icons.save_alt),
                                label: const Text('保存到相册'),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          '请使用导入功能扫描此二维码，或截屏后在同一设备上导入。',
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  if (error != null) ...[
                    Text(
                      error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            try {
                              if (action == 'copy') {
                                await Clipboard.setData(
                                  ClipboardData(text: backup.jsonText),
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('已复制加密备份 JSON')),
                                );
                                Navigator.of(context).pop();
                                return;
                              }
                              if (action == 'file') {
                                await KeyBackupFileHelper.saveBackupFile(
                                  backup,
                                  backup.jsonText,
                                );
                                if (!context.mounted) return;
                                Navigator.of(context).pop();
                                return;
                              }
                              if (action == 'qr') {
                                if (!showQr) {
                                  setState(() {
                                    showQr = true;
                                  });
                                  return;
                                }
                                Navigator.of(context).pop();
                                return;
                              }
                            } catch (e) {
                              setState(() {
                                error = '导出失败：$e';
                              });
                            }
                          },
                          icon: Icon(action == 'copy'
                              ? Icons.copy
                              : action == 'file'
                                  ? Icons.save_alt
                                  : Icons.qr_code),
                          label: Text(action == 'copy'
                              ? '复制 JSON'
                              : action == 'file'
                                  ? '保存文件'
                                  : showQr
                                      ? '完成'
                                      : '下一步'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close),
                          label: const Text('取消'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _backupQrImage(String data, double size) {
    return QrImageView(
      data: data,
      version: QrVersions.auto,
      size: size,
      errorCorrectionLevel: _backupQrErrorCorrectionLevel,
      backgroundColor: Colors.white,
    );
  }

  Future<Uint8List> _buildBackupQrPng(String data) async {
    final painter = QrPainter(
      data: data,
      version: QrVersions.auto,
      errorCorrectionLevel: _backupQrErrorCorrectionLevel,
      gapless: false,
      emptyColor: Colors.white,
    );
    final imageData = await painter.toImageData(
      1536,
      format: ui.ImageByteFormat.png,
    );
    if (imageData == null) {
      throw const AppError('无法生成二维码图片');
    }
    return imageData.buffer.asUint8List();
  }

  Future<void> _saveQrToGallery(KeyBackupExport backup) async {
    if (PlatformInfo.isWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('网页版暂不支持保存到相册')),
      );
      return;
    }

    try {
      final bytes = await _buildBackupQrPng(backup.jsonText);
      await Gal.putImageBytes(
        bytes,
        album: '匿爪',
        name: backup.fileName.replaceAll(RegExp(r'\.json$'), '-qr.png'),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('二维码已保存到相册')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存二维码失败：$e')),
      );
    }
  }

  Future<void> _showFullScreenQr(KeyBackupExport backup) {
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.white,
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            title: const Text('备份二维码'),
            actions: [
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final qrSize = math.min(
                  constraints.maxWidth - 32,
                  constraints.maxHeight - 96,
                );
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: _backupQrImage(
                            backup.jsonText,
                            qrSize.clamp(220.0, 720.0).toDouble(),
                          ),
                        ),
                      ),
                      Text(
                        '请用另一台设备扫描，或截屏后从相册导入。',
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: Colors.black87),
                        textAlign: TextAlign.center,
                      ),
                      if (!PlatformInfo.isWeb) ...[
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _saveQrToGallery(backup),
                          icon: const Icon(Icons.save_alt),
                          label: const Text('保存到相册'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final record = ref.watch(identityKeyRecordProvider);
    final keyring = ref.watch(identityKeyringProvider);

    return Scaffold(
      backgroundColor: isDark ? Colors.black : const Color(0xFFF2F2F7),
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
        title: const Text('设备安全'),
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
          onExportPublicKey:
              key == null || _busy ? null : () => _exportPublicKey(key),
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

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _fileNameController.text =
        'e2ee-backup-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.json';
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
      _fileNameController.text.trim().isNotEmpty &&
      _fileNameController.text.trim().endsWith('.json');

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
      } else if (!_fileNameController.text.trim().endsWith('.json')) {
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
    });

    try {
      final backup = await widget.repository.exportEncryptedKeyBackup(
        _passwordController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(backup);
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

  @override
  Widget build(BuildContext context) {
    return Material(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(context).height * 0.76,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 120),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '导出加密密钥备份',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '备份密码不会保存。任何获得备份文件和密码的人都可能恢复你的密钥。',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _fileNameController,
                    enabled: !_busy,
                    decoration: const InputDecoration(
                      labelText: '文件名（必须以 .json 结尾）',
                    ),
                    onChanged: (_) => _updateValidation(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordController,
                    enabled: !_busy,
                    obscureText: true,
                    decoration:
                        const InputDecoration(labelText: '备份密码（至少 12 位）'),
                    onChanged: (_) => _updateValidation(),
                  ),
                  const SizedBox(height: 12),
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
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed:
                              _busy ? null : () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _canExport ? _generateBackup : null,
                          child: _busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('生成备份'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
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
  String _importMode = 'text'; // text, file, qr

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

  String? _firstBarcodeValue(BarcodeCapture? capture) {
    if (capture == null) {
      return null;
    }
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return null;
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

  Future<void> _scanQrCodeFromGallery() async {
    final picked = await KeyBackupFileHelper.pickImageFromGallery();
    if (picked == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未选择图片')),
      );
      return;
    }

    try {
      final barcode = await _analyzeQrImagePath(picked.path);
      if (!mounted) return;
      if (barcode == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未识别到二维码，请换一张图片重试')),
        );
        return;
      }
      setState(() {
        _backupController.text = barcode;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已从相册导入二维码备份内容')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '从相册识别失败：$e');
    }
  }

  Future<String?> _analyzeQrImagePath(String path) async {
    final controller = MobileScannerController(
      autoStart: false,
      formats: const [BarcodeFormat.qrCode],
    );
    try {
      final capture = await controller.analyzeImage(path);
      return _firstBarcodeValue(capture);
    } finally {
      await controller.dispose();
    }
  }

  Future<void> _scanQrCode() async {
    final controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      torchEnabled: false,
    );
    var scanHandled = false;

    Future<void> finishScan(BuildContext sheetContext, String value) async {
      if (scanHandled) {
        return;
      }
      scanHandled = true;
      await controller.stop();
      if (sheetContext.mounted) {
        Navigator.of(sheetContext).pop(value);
      }
    }

    final scannedJson = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: SizedBox(
            height: 560,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '扫描二维码',
                        style: TextStyle(color: Colors.white, fontSize: 18),
                      ),
                      IconButton(
                        color: Colors.white,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: MobileScanner(
                    controller: controller,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, child) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            '无法打开摄像头，请检查相机权限后重试。\n${error.errorDetails?.message ?? error.errorCode.name}',
                            style: const TextStyle(color: Colors.white),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    },
                    onDetect: (capture) async {
                      final barcode = _firstBarcodeValue(capture);
                      if (barcode != null) {
                        await finishScan(context, barcode);
                      }
                    },
                  ),
                ),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () async {
                            final picked = await KeyBackupFileHelper
                                .pickImageFromGallery();
                            if (picked == null) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('未选择图片')),
                                );
                              }
                              return;
                            }

                            try {
                              final barcode =
                                  await _analyzeQrImagePath(picked.path);
                              if (barcode != null) {
                                if (context.mounted) {
                                  await finishScan(context, barcode);
                                }
                              } else {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text('未识别到二维码，请换一张图片重试')),
                                  );
                                }
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('从相册识别失败：$e')),
                                );
                              }
                            }
                          },
                          icon: const Icon(Icons.photo_library),
                          label: const Text('从相册选择'),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '请将二维码置于取景框中，识别后会自动返回备份内容，也可以从相册选择二维码图片。',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    await controller.dispose();

    if (scannedJson != null && mounted) {
      setState(() {
        _backupController.text = scannedJson;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已识别二维码备份内容')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(context).height * 0.82,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '导入密钥备份',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  const Text('选择导入方式：'),
                  const SizedBox(height: 12),
                  _buildImportModeOption(
                    context,
                    mode: 'text',
                    title: '粘贴 JSON',
                    subtitle: '直接粘贴加密备份文本',
                    icon: Icons.paste,
                  ),
                  const SizedBox(height: 8),
                  if (!PlatformInfo.isWeb)
                    _buildImportModeOption(
                      context,
                      mode: 'file',
                      title: '选择文件',
                      subtitle: '从 JSON 文件导入',
                      icon: Icons.folder_open,
                    ),
                  const SizedBox(height: 8),
                  _buildImportModeOption(
                    context,
                    mode: 'qr',
                    title: '扫码或相册导入',
                    subtitle: PlatformInfo.isWeb
                        ? '网页版暂不支持二维码导入'
                        : '使用相机扫描，或从相册选择二维码图片',
                    icon: Icons.qr_code_scanner,
                    enabled: !PlatformInfo.isWeb,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passwordController,
                    enabled: !_busy,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '备份密码',
                      helperText: '请填写导入备份时使用的加密密码',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _onChanged(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (_importMode == 'text') ...[
                    const Text('粘贴加密备份 JSON。'),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _backupController,
                      enabled: !_busy,
                      minLines: 5,
                      maxLines: 8,
                      decoration: const InputDecoration(
                        labelText: '加密备份 JSON',
                        alignLabelWithHint: true,
                        border: OutlineInputBorder(),
                      ),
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
                        '已读取备份内容，长度 ${_backupController.text.length} 字符',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ] else if (_importMode == 'qr') ...[
                    const Text('扫描或选择备份二维码：'),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed:
                          _busy || PlatformInfo.isWeb ? null : _scanQrCode,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('打开摄像头扫描'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: _busy || PlatformInfo.isWeb
                          ? null
                          : _scanQrCodeFromGallery,
                      icon: const Icon(Icons.photo_library),
                      label: const Text('从相册导入'),
                    ),
                    if (PlatformInfo.isWeb) ...[
                      const SizedBox(height: 8),
                      Text(
                        '网页版暂不支持扫码导入，建议使用文件导入或粘贴备份 JSON。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed:
                              _busy ? null : () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _canImport ? _import : null,
                          child: _busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('导入'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImportModeOption(
    BuildContext context, {
    required String mode,
    required String title,
    required String subtitle,
    required IconData icon,
    bool enabled = true,
  }) {
    final isSelected = _importMode == mode;
    final backgroundColor = enabled
        ? isSelected
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.surfaceContainerHighest
        : Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.7);
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap:
            _busy || !enabled ? null : () => setState(() => _importMode = mode),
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
                    Text(subtitle,
                        style: Theme.of(context).textTheme.labelSmall),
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
    required this.onExportPublicKey,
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
  final Future<void> Function()? onExportPublicKey;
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
                        key == null ? '此设备尚未启用加密身份' : '此设备已启用端到端加密',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  key == null
                      ? '生成设备密钥后，才能发送和接收端到端加密消息。'
                      : '你的私钥只保存在本机。请备份密钥，避免换机或重装后无法读取旧消息。',
                ),
                if (key != null) ...[
                  const SizedBox(height: 16),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 8),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: const Text('高级信息'),
                    subtitle: const Text('仅用于调试、验证和故障排查。普通使用无需查看。'),
                    children: [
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
                        value: key.serverDeviceId ?? '尚未上传公钥',
                      ),
                    ],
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: busy ? null : onGenerate,
                icon: const Icon(Icons.add_moderator_outlined),
                label: Text(key == null ? '生成设备密钥' : '更换此设备密钥'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.tonalIcon(
                onPressed: onUpload,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('上传设备公钥'),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onExport,
                icon: const Icon(Icons.lock_outline),
                label: const Text('备份密钥'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onExportPublicKey,
                icon: const Icon(Icons.ios_share_outlined),
                label: const Text('导出公钥'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('恢复密钥'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('删除本地密钥'),
              ),
            ),
          ],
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface,
                height: 1.35,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
