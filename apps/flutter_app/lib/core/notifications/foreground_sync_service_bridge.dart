import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final foregroundSyncServiceBridgeProvider =
    Provider<ForegroundSyncServiceBridge>(
  (ref) => const ForegroundSyncServiceBridge(),
);

class ForegroundSyncServiceBridge {
  const ForegroundSyncServiceBridge();

  static const _channel = MethodChannel('e2ee/foreground_sync');

  Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> stop() async {
    try {
      return await _channel.invokeMethod<bool>('stop') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isRunning() async {
    try {
      return await _channel.invokeMethod<bool>('isRunning') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
