import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_config.dart';

final apiBaseUrlControllerProvider =
    StateNotifierProvider<ApiBaseUrlController, String>((ref) {
  return ApiBaseUrlController();
});

class ApiBaseUrlController extends StateNotifier<String> {
  ApiBaseUrlController({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        super(AppConfig.apiBaseUrl);

  static const _storageKey = 'e2ee.apiBaseUrl';
  final FlutterSecureStorage _storage;

  Future<void> load() async {
    final saved = await _storage.read(key: _storageKey);
    if (saved != null && saved.trim().isNotEmpty) {
      state = _normalize(saved);
    }
  }

  Future<void> setBaseUrl(String value) async {
    final normalized = _normalize(value);
    await _storage.write(key: _storageKey, value: normalized);
    state = normalized;
  }

  Future<void> reset() async {
    await _storage.delete(key: _storageKey);
    state = AppConfig.apiBaseUrl;
  }

  String _normalize(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('请输入有效的 API 地址');
    }
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
