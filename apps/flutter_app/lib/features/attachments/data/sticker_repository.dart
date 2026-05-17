import 'dart:typed_data';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final stickerRepositoryProvider = Provider<StickerRepository>((ref) {
  return StickerRepository();
});

class StickerRepository {
  Future<Directory> _stickersDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'stickers'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> importSticker(Uint8List bytes, String filename) async {
    final dir = await _stickersDir();
    final safe = filename.replaceAll(RegExp(r"[^\w\-.]"), '_');
    final file = File(p.join(dir.path, safe));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<List<Map<String, dynamic>>> listStickers() async {
    final dir = await _stickersDir();
    final files = dir.listSync().whereType<File>().toList();
    return files
        .map((f) => {
              'path': f.path,
              'name': p.basename(f.path),
              'size': f.lengthSync(),
            })
        .toList();
  }

  Future<void> deleteSticker(String name) async {
    final dir = await _stickersDir();
    final file = File(p.join(dir.path, name));
    if (await file.exists()) await file.delete();
  }

  Future<Uint8List?> readStickerBytes(String name) async {
    final dir = await _stickersDir();
    final file = File(p.join(dir.path, name));
    if (await file.exists()) return await file.readAsBytes();
    return null;
  }
}
