import 'dart:io';

import 'package:flutter/services.dart';

/// Platform bridge for Android-only capabilities (app paths, VpnService, SAF file picker).
class AndroidBridge {
  static const _channel = MethodChannel('com.kazenlo.app/platform');

  static bool get isAndroid => Platform.isAndroid;

  static Future<Map<String, String>> getPaths() async {
    final res = await _channel.invokeMapMethod<String, dynamic>('getPaths');
    if (res == null) {
      throw const FormatException('无法获取 Android 应用目录。');
    }
    return {
      'filesDir': (res['filesDir'] as String?) ?? '',
      'nativeLibDir': (res['nativeLibDir'] as String?) ?? '',
    };
  }

  /// Request Android VPN permission (if needed) and start KazenloVpnService.
  static Future<bool> startVpn(int mixedPort) async {
    final ok = await _channel.invokeMethod<bool>('startVpn', {
      'mixedPort': mixedPort,
    });
    return ok == true;
  }

  static Future<void> stopVpn() async {
    await _channel.invokeMethod<void>('stopVpn');
  }

  static Future<bool> isVpnRunning() async {
    final ok = await _channel.invokeMethod<bool>('isVpnRunning');
    return ok == true;
  }

  /// Open a text config file via Android Storage Access Framework.
  static Future<Map<String, String>?> pickOpenFileText() async {
    final res = await _channel.invokeMapMethod<String, dynamic>('pickOpenFile');
    if (res == null) return null;
    final text = res['text'] as String?;
    if (text == null) return null;
    return {
      'name': (res['name'] as String?) ?? 'imported.yaml',
      'text': text,
    };
  }

  /// Save text config via Android Storage Access Framework.
  static Future<bool> saveFileText(String suggestedName, String text) async {
    final ok = await _channel.invokeMethod<bool>('saveFile', {
      'name': suggestedName,
      'text': text,
    });
    return ok == true;
  }
}
