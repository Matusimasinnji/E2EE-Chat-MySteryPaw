import 'dart:convert';
import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/platform/platform_info.dart';
import '../../../security/key_backup_models.dart';

class KeyBackupFileHelper {
  static Future<void> saveBackupFile(
    KeyBackupExport backup,
    String jsonText,
  ) async {
    if (PlatformInfo.isWeb) {
      // Web: trigger browser download
      _downloadFileWeb(backup.fileName, jsonText);
    } else {
      // Mobile: save to documents or use share
      await _saveBackupFileNative(backup.fileName, jsonText);
    }
  }

  static void _downloadFileWeb(String fileName, String jsonText) {
    // This is implemented via JavaScript bridge
    // Can be enhanced with universal_html or similar
    throw UnimplementedError(
      'File download on web should be handled by browser download dialog',
    );
  }

  static Future<void> _saveBackupFileNative(
    String fileName,
    String jsonText,
  ) async {
    if (!io.Platform.isAndroid && !io.Platform.isIOS) {
      throw UnimplementedError(
        'File saving not supported on this platform',
      );
    }

    final directory = await getApplicationDocumentsDirectory();
    final file = io.File('${directory.path}/$fileName');
    await file.writeAsString(jsonText);

    // Share the file
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: '密钥备份文件：$fileName',
      ),
    );
  }

  /// Pick a JSON file for importing
  static Future<String?> pickBackupJsonFile() async {
    if (PlatformInfo.isWeb) {
      // Web: file input is handled differently
      return null;
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result != null && result.files.isNotEmpty) {
        final pickedFile = result.files.first;
        final bytes = pickedFile.bytes ??
            (pickedFile.path == null
                ? null
                : await io.File(pickedFile.path!).readAsBytes());
        if (bytes != null) {
          return utf8.decode(bytes);
        }
      }
    } catch (e) {
      // File picker might not be available
      return null;
    }
    return null;
  }

  /// Pick an image from gallery to scan as QR code
  static Future<XFile?> pickImageFromGallery() async {
    if (PlatformInfo.isWeb) {
      return null;
    }

    try {
      return await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (e) {
      return null;
    }
  }
}
