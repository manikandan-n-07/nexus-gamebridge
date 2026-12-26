import 'dart:async';
import 'package:flutter/services.dart';

class DeviceBridge {
  static const MethodChannel _channel = MethodChannel('com.nexus.gamebridge/device');
  static const EventChannel _gyroChannel = EventChannel('com.nexus.gamebridge/gyro');

  static Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } catch (_) {}
  }

  static Future<void> setImmersive(bool enabled) async {
    try {
      await _channel.invokeMethod('setImmersive', {'enabled': enabled});
    } catch (_) {}
  }

  static Future<void> vibrate(int lowFreq, int highFreq, int durationMs) async {
    try {
      await _channel.invokeMethod('vibrate', {
        'low': lowFreq,
        'high': highFreq,
        'durationMs': durationMs,
      });
    } catch (_) {}
  }

  static Future<String?> loadPrefs() async {
    try {
      return await _channel.invokeMethod<String>('loadPrefs');
    } catch (_) {
      return null;
    }
  }

  static Future<void> savePrefs(String json) async {
    try {
      await _channel.invokeMethod('savePrefs', {'json': json});
    } catch (_) {}
  }

  static Future<void> acquireMulticastLock() async {
    try {
      await _channel.invokeMethod('acquireMulticastLock');
    } catch (_) {}
  }

  static Future<void> releaseMulticastLock() async {
    try {
      await _channel.invokeMethod('releaseMulticastLock');
    } catch (_) {}
  }

  static Future<Map<String, List<String>>> getNetworkHints() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getNetworkHints');
      if (raw == null) return const {};
      return raw.map(
        (k, v) => MapEntry(k, (v as List<dynamic>? ?? []).map((e) => e.toString()).toList()),
      );
    } catch (_) {
      return const {};
    }
  }

  static Stream<double> gyroRollStream() {
    try {
      return _gyroChannel.receiveBroadcastStream().map((e) => (e as num).toDouble());
    } catch (_) {
      return const Stream.empty();
    }
  }
}
