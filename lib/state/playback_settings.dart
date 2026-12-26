import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0.9.0 新增的播放相关开关（持久化到 SharedPreferences）。
class PlaybackSettings {
  /// 播放页常亮
  final bool keepAwake;

  /// 允许移动网络下播放/下载（忽略移动网络提示）
  final bool allowCellular;

  /// 音量均衡（dynaudnorm）
  final bool normalizeVolume;

  /// 淡入淡出
  final bool fadeInOut;

  /// 边听边存（仅常听歌曲自动缓存）
  final bool autoCacheFrequent;

  /// 后台播放保护（前台服务 + 引导关闭电池优化）
  final bool backgroundProtect;

  /// 拔出耳机 / 断开蓝牙时自动暂停
  final bool externalAutoPause;

  /// 被其他音频（来电/通知）打断时暂停
  final bool externalAudioFocus;

  /// 桌面歌词悬浮窗
  final bool desktopLyrics;

  const PlaybackSettings({
    this.keepAwake = true,
    this.allowCellular = true,
    this.normalizeVolume = false,
    this.fadeInOut = true,
    this.autoCacheFrequent = false,
    this.backgroundProtect = true,
    this.externalAutoPause = true,
    this.externalAudioFocus = true,
    this.desktopLyrics = false,
  });

  PlaybackSettings copyWith({
    bool? keepAwake,
    bool? allowCellular,
    bool? normalizeVolume,
    bool? fadeInOut,
    bool? autoCacheFrequent,
    bool? backgroundProtect,
    bool? externalAutoPause,
    bool? externalAudioFocus,
    bool? desktopLyrics,
  }) {
    return PlaybackSettings(
      keepAwake: keepAwake ?? this.keepAwake,
      allowCellular: allowCellular ?? this.allowCellular,
      normalizeVolume: normalizeVolume ?? this.normalizeVolume,
      fadeInOut: fadeInOut ?? this.fadeInOut,
      autoCacheFrequent: autoCacheFrequent ?? this.autoCacheFrequent,
      backgroundProtect: backgroundProtect ?? this.backgroundProtect,
      externalAutoPause: externalAutoPause ?? this.externalAutoPause,
      externalAudioFocus: externalAudioFocus ?? this.externalAudioFocus,
      desktopLyrics: desktopLyrics ?? this.desktopLyrics,
    );
  }

  Map<String, dynamic> toJson() => {
        'keepAwake': keepAwake,
        'allowCellular': allowCellular,
        'normalizeVolume': normalizeVolume,
        'fadeInOut': fadeInOut,
        'autoCacheFrequent': autoCacheFrequent,
        'backgroundProtect': backgroundProtect,
        'externalAutoPause': externalAutoPause,
        'externalAudioFocus': externalAudioFocus,
        'desktopLyrics': desktopLyrics,
      };

  factory PlaybackSettings.fromJson(Map<String, dynamic> j) => PlaybackSettings(
        keepAwake: j['keepAwake'] as bool? ?? true,
        allowCellular: j['allowCellular'] as bool? ?? true,
        normalizeVolume: j['normalizeVolume'] as bool? ?? false,
        fadeInOut: j['fadeInOut'] as bool? ?? true,
        autoCacheFrequent: j['autoCacheFrequent'] as bool? ?? false,
        backgroundProtect: j['backgroundProtect'] as bool? ?? true,
        externalAutoPause: j['externalAutoPause'] as bool? ?? true,
        externalAudioFocus: j['externalAudioFocus'] as bool? ?? true,
        desktopLyrics: j['desktopLyrics'] as bool? ?? false,
      );
}

/// 供 PlayerController 同步读取（避免控制器之间循环依赖）。
class PlaybackPrefs {
  static bool normalizeVolume = false;
  static bool fadeInOut = true;
  static bool externalAutoPause = true;
  static bool externalAudioFocus = true;
  static bool allowCellular = true;
  static bool autoCacheFrequent = false;

  static void apply(PlaybackSettings s) {
    normalizeVolume = s.normalizeVolume;
    fadeInOut = s.fadeInOut;
    externalAutoPause = s.externalAutoPause;
    externalAudioFocus = s.externalAudioFocus;
    allowCellular = s.allowCellular;
    autoCacheFrequent = s.autoCacheFrequent;
  }
}

class PlaybackSettingsController extends StateNotifier<PlaybackSettings> {
  PlaybackSettingsController() : super(const PlaybackSettings()) {
    PlaybackPrefs.apply(state);
  }

  static const _key = 'playback_settings_v1';

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final map = _decode(raw);
      if (map == null) return;
      final s = PlaybackSettings.fromJson(map);
      PlaybackPrefs.apply(s);
      if (mounted) state = s;
    } catch (_) {}
  }

  Future<void> update(PlaybackSettings Function(PlaybackSettings) fn) async {
    final next = fn(state);
    PlaybackPrefs.apply(next);
    state = next;
    await _persist();
  }

  Future<void> setKeepAwake(bool v) => update((s) => s.copyWith(keepAwake: v));
  Future<void> setAllowCellular(bool v) => update((s) => s.copyWith(allowCellular: v));
  Future<void> setNormalizeVolume(bool v) => update((s) => s.copyWith(normalizeVolume: v));
  Future<void> setFadeInOut(bool v) => update((s) => s.copyWith(fadeInOut: v));
  Future<void> setAutoCacheFrequent(bool v) => update((s) => s.copyWith(autoCacheFrequent: v));
  Future<void> setBackgroundProtect(bool v) => update((s) => s.copyWith(backgroundProtect: v));
  Future<void> setExternalAutoPause(bool v) => update((s) => s.copyWith(externalAutoPause: v));
  Future<void> setExternalAudioFocus(bool v) => update((s) => s.copyWith(externalAudioFocus: v));
  Future<void> setDesktopLyrics(bool v) => update((s) => s.copyWith(desktopLyrics: v));

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, _encode(state.toJson()));
    } catch (_) {}
  }

  static Map<String, dynamic>? _decode(String raw) {
    try {
      final v = jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  static String _encode(Map<String, dynamic> m) {
    final buf = StringBuffer('{');
    var first = true;
    m.forEach((k, v) {
      if (!first) buf.write(',');
      first = false;
      buf.write('"$k":');
      if (v is bool) {
        buf.write(v ? 'true' : 'false');
      } else {
        buf.write('"${v.toString().replaceAll('"', '\\"')}"');
      }
    });
    buf.write('}');
    return buf.toString();
  }
}

final playbackSettingsProvider =
    StateNotifierProvider<PlaybackSettingsController, PlaybackSettings>((ref) {
  final controller = PlaybackSettingsController();
  controller.restore();
  return controller;
});
