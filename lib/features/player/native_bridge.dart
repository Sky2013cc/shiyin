import 'dart:io';

import 'package:flutter/services.dart';

/// 与 Android 原生交互（桌面歌词悬浮窗 / 电池优化引导）。
/// 非 Android 平台全部安全空操作。
class NativeBridge {
  static const MethodChannel _channel = MethodChannel('app.shiyin/native');

  static bool get _android => Platform.isAndroid;

  static Future<bool> hasOverlayPermission() async {
    if (!_android) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('hasOverlayPermission');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestOverlayPermission() async {
    if (!_android) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('requestOverlayPermission');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 开启/更新/关闭桌面歌词悬浮窗。返回是否成功显示。
  static Future<bool> setLyricOverlay({
    required bool enabled,
    String text = '',
    bool playing = false,
  }) async {
    if (!_android) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('lyricOverlay', {
        'enabled': enabled,
        'text': text,
        'playing': playing,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Android 13+ 需要运行时通知权限，否则媒体控制通知不显示。
  static Future<void> requestNotificationPermission() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod('requestNotificationPermission');
    } catch (_) {}
  }

  static Future<void> requestIgnoreBatteryOptimization() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimization');
    } catch (_) {}
  }
}
