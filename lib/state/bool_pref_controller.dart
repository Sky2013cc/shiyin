import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一个布尔开关偏好。
class BoolPrefController extends StateNotifier<bool> {
  BoolPrefController(this.key, this.defaultValue) : super(defaultValue);

  final String key;
  final bool defaultValue;

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getBool(key);
      if (value != null && mounted) state = value;
    } catch (_) {}
  }

  Future<void> set(bool value) async {
    state = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }
}
