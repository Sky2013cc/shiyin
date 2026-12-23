import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../source/bilibili/bili_source.dart';

/// 音质偏好: auto / hires / standard
class SettingsController extends StateNotifier<String> {
  SettingsController(this._source) : super('auto');

  final BiliSource _source;
  static const _key = 'quality_pref_v1';

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_key);
      if (value != null && value.isNotEmpty) {
        _source.preferredQuality = value;
        if (mounted) state = value;
      }
    } catch (_) {}
  }

  Future<void> setQuality(String value) async {
    state = value;
    _source.preferredQuality = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value);
    } catch (_) {}
  }
}
