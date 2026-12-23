import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeSettings {
  final ThemeMode mode;
  final int seedValue;

  const ThemeSettings({this.mode = ThemeMode.system, this.seedValue = 0xFF6C5CE7});

  ThemeSettings copyWith({ThemeMode? mode, int? seedValue}) {
    return ThemeSettings(
      mode: mode ?? this.mode,
      seedValue: seedValue ?? this.seedValue,
    );
  }
}

class ThemeController extends StateNotifier<ThemeSettings> {
  ThemeController() : super(const ThemeSettings());

  static const _modeKey = 'theme_mode_v1';
  static const _seedKey = 'theme_seed_v1';

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeIndex = prefs.getInt(_modeKey);
      final seed = prefs.getInt(_seedKey);
      if (mounted) {
        state = ThemeSettings(
          mode: modeIndex == null
              ? ThemeMode.system
              : ThemeMode.values[modeIndex.clamp(0, ThemeMode.values.length - 1)],
          seedValue: seed ?? state.seedValue,
        );
      }
    } catch (_) {}
  }

  Future<void> setMode(ThemeMode mode) async {
    state = state.copyWith(mode: mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_modeKey, mode.index);
    } catch (_) {}
  }

  Future<void> setSeed(int value) async {
    state = state.copyWith(seedValue: value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_seedKey, value);
    } catch (_) {}
  }
}
