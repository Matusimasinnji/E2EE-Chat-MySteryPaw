import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as digest;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/auth/data/auth_repository.dart';
import '../../features/conversations/data/conversation_cache_repository.dart';
import '../../features/keys/data/device_key_repository.dart';
import '../../features/update/update_service.dart';
import '../auth/session_controller.dart';
import '../network/dio_factory.dart';
import '../sync/message_sync_controller.dart';
import 'biometric_auth_service.dart';

enum AppLockCredentialType {
  fourDigitPin,
  sixDigitPin,
  customDigitPin,
  pattern,
  password,
}

class AppLockSettings {
  const AppLockSettings({
    required this.enabled,
    required this.credentialType,
    required this.idleTimeoutSeconds,
    required this.biometricEnabled,
    required this.wipeOnFailuresEnabled,
    required this.failureThreshold,
    required this.crisisPasswordEnabled,
    this.customPinLength = 4,
  });

  static const disabled = AppLockSettings(
    enabled: false,
    credentialType: AppLockCredentialType.fourDigitPin,
    idleTimeoutSeconds: 60,
    biometricEnabled: false,
    wipeOnFailuresEnabled: false,
    failureThreshold: 10,
    crisisPasswordEnabled: false,
  );

  final bool enabled;
  final AppLockCredentialType credentialType;
  final int customPinLength;
  final int idleTimeoutSeconds;
  final bool biometricEnabled;
  final bool wipeOnFailuresEnabled;
  final int failureThreshold;
  final bool crisisPasswordEnabled;

  AppLockSettings copyWith({
    bool? enabled,
    AppLockCredentialType? credentialType,
    int? customPinLength,
    int? idleTimeoutSeconds,
    bool? biometricEnabled,
    bool? wipeOnFailuresEnabled,
    int? failureThreshold,
    bool? crisisPasswordEnabled,
  }) {
    return AppLockSettings(
      enabled: enabled ?? this.enabled,
      credentialType: credentialType ?? this.credentialType,
      customPinLength: customPinLength ?? this.customPinLength,
      idleTimeoutSeconds: idleTimeoutSeconds ?? this.idleTimeoutSeconds,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      wipeOnFailuresEnabled:
          wipeOnFailuresEnabled ?? this.wipeOnFailuresEnabled,
      failureThreshold: failureThreshold ?? this.failureThreshold,
      crisisPasswordEnabled:
          crisisPasswordEnabled ?? this.crisisPasswordEnabled,
    );
  }

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'credentialType': credentialType.name,
        'customPinLength': customPinLength,
        'idleTimeoutSeconds': idleTimeoutSeconds,
        'biometricEnabled': biometricEnabled,
        'wipeOnFailuresEnabled': wipeOnFailuresEnabled,
        'failureThreshold': failureThreshold,
        'crisisPasswordEnabled': crisisPasswordEnabled,
      };

  factory AppLockSettings.fromJson(Map<String, dynamic> json) {
    final type = AppLockCredentialType.values.firstWhere(
      (item) => item.name == json['credentialType']?.toString(),
      orElse: () => AppLockCredentialType.fourDigitPin,
    );
    return AppLockSettings(
      enabled: json['enabled'] == true,
      credentialType: type,
      customPinLength:
          (int.tryParse(json['customPinLength']?.toString() ?? '') ?? 4)
              .clamp(4, 32),
      idleTimeoutSeconds:
          (int.tryParse(json['idleTimeoutSeconds']?.toString() ?? '') ?? 60)
              .clamp(15, 24 * 60 * 60),
      biometricEnabled: json['biometricEnabled'] == true,
      wipeOnFailuresEnabled: json['wipeOnFailuresEnabled'] == true,
      failureThreshold: max(
          1, int.tryParse(json['failureThreshold']?.toString() ?? '') ?? 10),
      crisisPasswordEnabled: json['crisisPasswordEnabled'] == true,
    );
  }
}

class AppLockState {
  const AppLockState({
    required this.loaded,
    required this.settings,
    required this.locked,
    required this.failureCount,
    required this.availableBiometrics,
    this.destroyed = false,
  });

  static const initial = AppLockState(
    loaded: false,
    settings: AppLockSettings.disabled,
    locked: false,
    failureCount: 0,
    availableBiometrics: [],
  );

  final bool loaded;
  final AppLockSettings settings;
  final bool locked;
  final int failureCount;
  final List<String> availableBiometrics;
  final bool destroyed;

  bool get biometricsAvailable => availableBiometrics.isNotEmpty;

  AppLockState copyWith({
    bool? loaded,
    AppLockSettings? settings,
    bool? locked,
    int? failureCount,
    List<String>? availableBiometrics,
    bool? destroyed,
  }) {
    return AppLockState(
      loaded: loaded ?? this.loaded,
      settings: settings ?? this.settings,
      locked: locked ?? this.locked,
      failureCount: failureCount ?? this.failureCount,
      availableBiometrics: availableBiometrics ?? this.availableBiometrics,
      destroyed: destroyed ?? this.destroyed,
    );
  }
}

final biometricAuthServiceProvider = Provider<BiometricAuthService>((ref) {
  return const BiometricAuthService();
});

final appLockControllerProvider =
    StateNotifierProvider<AppLockController, AppLockState>((ref) {
  return AppLockController(ref);
});

class AppLockController extends StateNotifier<AppLockState> {
  AppLockController(this._ref, {FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        super(AppLockState.initial);

  static const _settingsKey = 'appLock.settings';
  static const _secretKey = 'appLock.secretHash';
  static const _saltKey = 'appLock.salt';
  static const _failureCountKey = 'appLock.failureCount';
  static const _crisisSecretKey = 'appLock.crisisSecretHash';
  static const _crisisSaltKey = 'appLock.crisisSalt';

  final Ref _ref;
  final FlutterSecureStorage _storage;
  final Random _random = Random.secure();

  Future<void> load() async {
    final settings = await _readSettings();
    final failures =
        int.tryParse(await _storage.read(key: _failureCountKey) ?? '') ?? 0;
    final biometrics =
        await _ref.read(biometricAuthServiceProvider).availableBiometrics();
    state = state.copyWith(
      loaded: true,
      settings: settings,
      locked: settings.enabled,
      failureCount: failures,
      availableBiometrics: biometrics,
    );
  }

  Future<void> refreshBiometrics() async {
    final biometrics =
        await _ref.read(biometricAuthServiceProvider).availableBiometrics();
    state = state.copyWith(availableBiometrics: biometrics);
  }

  Future<void> enable({
    required AppLockCredentialType credentialType,
    required String secret,
    required int customPinLength,
    required int idleTimeoutSeconds,
    required bool biometricEnabled,
    required bool wipeOnFailuresEnabled,
    required int failureThreshold,
  }) async {
    _validateSecret(credentialType, secret, customPinLength);
    final salt = _randomSalt();
    await _storage.write(key: _saltKey, value: salt);
    await _storage.write(key: _secretKey, value: _hashSecret(salt, secret));
    await _storage.write(key: _failureCountKey, value: '0');
    await _storage.delete(key: _crisisSecretKey);
    await _storage.delete(key: _crisisSaltKey);
    final settings = AppLockSettings(
      enabled: true,
      credentialType: credentialType,
      customPinLength: customPinLength.clamp(4, 32),
      idleTimeoutSeconds: idleTimeoutSeconds.clamp(15, 24 * 60 * 60),
      biometricEnabled: biometricEnabled && state.biometricsAvailable,
      wipeOnFailuresEnabled: wipeOnFailuresEnabled,
      failureThreshold: max(1, failureThreshold),
      crisisPasswordEnabled: false,
    );
    await _writeSettings(settings);
    state = state.copyWith(
      settings: settings,
      locked: false,
      failureCount: 0,
      destroyed: false,
    );
  }

  Future<void> disable() async {
    await _storage.delete(key: _settingsKey);
    await _storage.delete(key: _secretKey);
    await _storage.delete(key: _saltKey);
    await _storage.delete(key: _failureCountKey);
    await _storage.delete(key: _crisisSecretKey);
    await _storage.delete(key: _crisisSaltKey);
    state = state.copyWith(
      settings: AppLockSettings.disabled,
      locked: false,
      failureCount: 0,
      destroyed: false,
    );
  }

  Future<void> updateSettings(AppLockSettings settings) async {
    final next = settings.copyWith(
      biometricEnabled: settings.biometricEnabled && state.biometricsAvailable,
      customPinLength: settings.customPinLength.clamp(4, 32),
      idleTimeoutSeconds: settings.idleTimeoutSeconds.clamp(15, 24 * 60 * 60),
      failureThreshold: max(1, settings.failureThreshold),
    );
    await _writeSettings(next);
    state = state.copyWith(settings: next);
  }

  Future<void> lock() async {
    if (!state.settings.enabled || state.locked) return;
    state = state.copyWith(locked: true);
  }

  Future<bool> unlockWithSecret(String secret) async {
    if (await _matchesCrisisPassword(secret)) {
      await destroyLocalDataAndSignOut();
      return false;
    }
    final salt = await _storage.read(key: _saltKey);
    final expected = await _storage.read(key: _secretKey);
    if (salt == null || expected == null) return false;
    if (_hashSecret(salt, secret) == expected) {
      await _storage.write(key: _failureCountKey, value: '0');
      state = state.copyWith(locked: false, failureCount: 0);
      return true;
    }
    final failures = state.failureCount + 1;
    await _storage.write(key: _failureCountKey, value: failures.toString());
    state = state.copyWith(failureCount: failures);
    if (state.settings.wipeOnFailuresEnabled &&
        failures >= state.settings.failureThreshold) {
      await destroyLocalDataAndSignOut();
    }
    return false;
  }

  Future<void> setCrisisPassword({
    required String secret,
  }) async {
    _validateSecret(
      state.settings.credentialType,
      secret,
      state.settings.customPinLength,
    );
    final mainSalt = await _storage.read(key: _saltKey);
    final mainExpected = await _storage.read(key: _secretKey);
    if (mainSalt != null &&
        mainExpected != null &&
        _hashSecret(mainSalt, secret) == mainExpected) {
      throw StateError('危机密码不能和应用锁密码相同');
    }
    final salt = _randomSalt();
    await _storage.write(key: _crisisSaltKey, value: salt);
    await _storage.write(
      key: _crisisSecretKey,
      value: _hashSecret(salt, secret),
    );
    final settings = state.settings.copyWith(crisisPasswordEnabled: true);
    await _writeSettings(settings);
    state = state.copyWith(settings: settings);
  }

  Future<void> clearCrisisPassword() async {
    await _storage.delete(key: _crisisSecretKey);
    await _storage.delete(key: _crisisSaltKey);
    final settings = state.settings.copyWith(crisisPasswordEnabled: false);
    await _writeSettings(settings);
    state = state.copyWith(settings: settings);
  }

  Future<bool> _matchesCrisisPassword(String secret) async {
    if (!state.settings.crisisPasswordEnabled) return false;
    final salt = await _storage.read(key: _crisisSaltKey);
    final expected = await _storage.read(key: _crisisSecretKey);
    if (salt == null || expected == null) return false;
    return _hashSecret(salt, secret) == expected;
  }

  Future<bool> unlockWithBiometrics() async {
    if (!state.settings.biometricEnabled) {
      return false;
    }
    if (!state.biometricsAvailable) {
      await refreshBiometrics();
      if (!state.biometricsAvailable) return false;
    }
    final ok = await _ref
        .read(biometricAuthServiceProvider)
        .authenticate(reason: '使用生物识别解锁应用');
    if (ok) {
      await _storage.write(key: _failureCountKey, value: '0');
      state = state.copyWith(locked: false, failureCount: 0);
    }
    return ok;
  }

  Future<void> destroyLocalDataAndSignOut() async {
    final userId = _ref.read(sessionControllerProvider).user?.id;
    if (userId != null) {
      try {
        await _ref.read(conversationCacheRepositoryProvider).clearAll(userId);
      } catch (_) {}
      try {
        await _ref.read(deviceKeyRepositoryProvider).deleteLocalIdentityKey();
      } catch (_) {}
    }
    try {
      await _ref.read(authRepositoryProvider).logout();
    } catch (_) {}
    try {
      await UpdateService().clearCache();
    } catch (_) {}
    try {
      await _ref.read(sessionCookieStoreProvider).clear();
    } catch (_) {}
    _ref.read(messageSyncControllerProvider.notifier).stop();
    await _storage.deleteAll();
    await _ref.read(sessionControllerProvider.notifier).clear();
    state = AppLockState.initial.copyWith(loaded: true, destroyed: true);
  }

  Future<AppLockSettings> _readSettings() async {
    final raw = await _storage.read(key: _settingsKey);
    if (raw == null || raw.isEmpty) return AppLockSettings.disabled;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppLockSettings.fromJson(decoded);
      }
    } catch (_) {}
    return AppLockSettings.disabled;
  }

  Future<void> _writeSettings(AppLockSettings settings) {
    return _storage.write(
      key: _settingsKey,
      value: jsonEncode(settings.toJson()),
    );
  }

  void _validateSecret(
    AppLockCredentialType type,
    String secret,
    int customPinLength,
  ) {
    final digitOnly = RegExp(r'^\d+$');
    switch (type) {
      case AppLockCredentialType.fourDigitPin:
        if (secret.length != 4 || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 4 位纯数字 PIN');
        }
        break;
      case AppLockCredentialType.sixDigitPin:
        if (secret.length != 6 || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 6 位纯数字 PIN');
        }
        break;
      case AppLockCredentialType.customDigitPin:
        if (secret.length != customPinLength || !digitOnly.hasMatch(secret)) {
          throw StateError('请输入 $customPinLength 位纯数字 PIN');
        }
        break;
      case AppLockCredentialType.pattern:
        final points = secret.split('-').where((item) => item.isNotEmpty);
        if (points.length < 4) {
          throw StateError('图案 PIN 至少连接 4 个点');
        }
        break;
      case AppLockCredentialType.password:
        final hasLetter = RegExp(r'[A-Za-z]').hasMatch(secret);
        final hasDigit = RegExp(r'\d').hasMatch(secret);
        final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(secret);
        if (secret.length < 4 || !hasLetter || !hasDigit || !hasSymbol) {
          throw StateError('密码至少 4 个字符，并包含字母、数字和符号');
        }
        break;
    }
  }

  String _randomSalt() {
    final bytes = List<int>.generate(24, (_) => _random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _hashSecret(String salt, String secret) {
    return digest.sha256.convert(utf8.encode('$salt::$secret')).toString();
  }
}
