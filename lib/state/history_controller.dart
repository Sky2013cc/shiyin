import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/models/track.dart';

/// 最近播放：先在内存合并再落盘，避免 restore 与首次 add 竞态互相覆盖。
class HistoryController extends StateNotifier<List<Track>> {
  HistoryController() : super(const []);

  static const _key = 'recent_tracks_v1';
  static const _maxItems = 100;
  bool _loaded = false;
  Future<void>? _loading;

  Future<void> restore() async {
    if (_loaded) return;
    _loading ??= _doRestore();
    await _loading;
  }

  Future<void> _doRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          final stored = <Track>[];
          for (final item in list) {
            if (item is Map) {
              stored.add(Track.fromJson(Map<String, dynamic>.from(item)));
            }
          }
          final merged = <Track>[
            ...state,
            ...stored.where((t) => !state.any((s) => s.id == t.id)),
          ].take(_maxItems).toList();
          if (mounted) state = merged;
        }
      }
    } catch (_) {
    } finally {
      _loaded = true;
    }
  }

  Future<void> add(Track track) async {
    await restore();
    final next = <Track>[
      track,
      ...state.where((t) => t.id != track.id),
    ].take(_maxItems).toList();
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(next.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> clear() async {
    await restore();
    state = const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}

class SearchHistoryController extends StateNotifier<List<String>> {
  SearchHistoryController() : super(const []);

  static const _key = 'search_history_v1';
  bool _loaded = false;
  Future<void>? _loading;

  Future<void> restore() async {
    if (_loaded) return;
    _loading ??= _doRestore();
    await _loading;
  }

  Future<void> _doRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_key);
      if (list != null) {
        final merged = <String>[
          ...state,
          ...list.where((x) => !state.contains(x)),
        ].take(20).toList();
        if (mounted) state = merged;
      }
    } catch (_) {
    } finally {
      _loaded = true;
    }
  }

  Future<void> add(String query) async {
    await restore();
    final q = query.trim();
    if (q.isEmpty) return;
    final next = <String>[q, ...state.where((x) => x != q)].take(20).toList();
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, next);
    } catch (_) {}
  }

  Future<void> clear() async {
    await restore();
    state = const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
