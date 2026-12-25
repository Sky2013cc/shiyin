import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeSettings {
  final ThemeMode mode;
  final int seedValue;

  /// 是否跟随系统壁纸动态取色（Material You）；默认关闭，用固定主题色。
  final bool dynamicColor;

  const ThemeSettings({
    this.mode = ThemeMode.system,
    this.seedValue = 0xFF4F6BFF,
    this.dynamicColor = false,
  });

  ThemeSettings copyWith({ThemeMode? mode, int? seedValue, bool? dynamicColor}) {
    return ThemeSettings(
      mode: mode ?? this.mode,
      seedValue: seedValue ?? this.seedValue,
      dynamicColor: dynamicColor ?? this.dynamicColor,
    );
  }
}

class ThemeController extends StateNotifier<ThemeSettings> {
  ThemeController() : super(const ThemeSettings());

  static const _modeKey = 'theme_mode_v1';
  static const _seedKey = 'theme_seed_v1';
  static const _dynamicKey = 'theme_dynamic_v1';

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeIndex = prefs.getInt(_modeKey);
      final seed = prefs.getInt(_seedKey);
      final dynamicColor = prefs.getBool(_dynamicKey);
      if (mounted) {
        state = ThemeSettings(
          mode: modeIndex == null
              ? ThemeMode.system
              : ThemeMode.values[modeIndex.clamp(0, ThemeMode.values.length - 1)],
          seedValue: seed ?? state.seedValue,
          dynamicColor: dynamicColor ?? false,
        );
      }
    } catch (_) {}
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_modeKey, state.mode.index);
      await prefs.setInt(_seedKey, state.seedValue);
      await prefs.setBool(_dynamicKey, state.dynamicColor);
    } catch (_) {}
  }

  Future<void> setMode(ThemeMode mode) async {
    state = state.copyWith(mode: mode);
    await _persist();
  }

  Future<void> setSeed(int value) async {
    state = state.copyWith(seedValue: value, dynamicColor: false);
    await _persist();
  }

  Future<void> setDynamicColor(bool enabled) async {
    state = state.copyWith(dynamicColor: enabled);
    await _persist();
  }
}
