import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/track.dart';

/// 本地歌单：用户手动创建 / 添加歌曲，持久化到 SharedPreferences。
class LocalPlaylist {
  final String id;
  final String name;
  final List<Track> tracks;
  final DateTime createdAt;
  final DateTime updatedAt;

  const LocalPlaylist({
    required this.id,
    required this.name,
    this.tracks = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  LocalPlaylist copyWith({String? name, List<Track>? tracks, DateTime? updatedAt}) {
    return LocalPlaylist(
      id: id,
      name: name ?? this.name,
      tracks: tracks ?? this.tracks,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tracks': tracks.map((t) => t.toJson()).toList(),
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory LocalPlaylist.fromJson(Map<String, dynamic> json) => LocalPlaylist(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '未命名歌单',
        tracks: (json['tracks'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Track.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (json['createdAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
            (json['updatedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch),
      );
}

class PlaylistController extends StateNotifier<List<LocalPlaylist>> {
  PlaylistController() : super(const []);

  static const _key = 'local_playlists_v1';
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
          final stored = <LocalPlaylist>[
            for (final item in list)
              if (item is Map) LocalPlaylist.fromJson(Map<String, dynamic>.from(item)),
          ];
          final merged = <LocalPlaylist>[
            ...state,
            ...stored.where((p) => !state.any((s) => s.id == p.id)),
          ];
          if (mounted) state = merged;
        }
      }
    } catch (_) {
    } finally {
      _loaded = true;
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode(state.map((p) => p.toJson()).toList()),
      );
    } catch (_) {}
  }

  static String _newId() =>
      'p_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  Future<LocalPlaylist> create(String name) async {
    await restore();
    final now = DateTime.now();
    final playlist = LocalPlaylist(
      id: _newId(),
      name: name.trim().isEmpty ? '新建歌单' : name.trim(),
      createdAt: now,
      updatedAt: now,
    );
    state = [playlist, ...state];
    await _persist();
    return playlist;
  }

  Future<bool> rename(String id, String name) async {
    await restore();
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final idx = state.indexWhere((p) => p.id == id);
    if (idx < 0) return false;
    final next = [...state];
    next[idx] = next[idx].copyWith(name: trimmed, updatedAt: DateTime.now());
    state = next;
    await _persist();
    return true;
  }

  Future<bool> delete(String id) async {
    await restore();
    final before = state.length;
    state = [...state.where((p) => p.id != id)];
    if (state.length == before) return false;
    await _persist();
    return true;
  }

  /// 添加曲目（按 track.id 去重），返回是否新增。
  Future<bool> addTrack(String playlistId, Track track) async {
    await restore();
    final idx = state.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    final playlist = state[idx];
    if (playlist.tracks.any((t) => t.id == track.id)) return false;
    final next = [...state];
    next[idx] = playlist.copyWith(
      tracks: [...playlist.tracks, track],
      updatedAt: DateTime.now(),
    );
    state = next;
    await _persist();
    return true;
  }

  /// 批量添加曲目（按 track.id 去重，含批次内部重复），只 persist 一次。
  /// 返回 (新增数, 跳过数)；歌单不存在时全部计入跳过。
  /// 导入几百首时逐首 addTrack 会把全部歌单 JSON 反复编码落盘，
  /// 批量接口把写放大降到每批一次。
  Future<({int added, int skipped})> addTracks(
    String playlistId,
    List<Track> tracks,
  ) async {
    await restore();
    final idx = state.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return (added: 0, skipped: tracks.length);
    final playlist = state[idx];
    final seen = playlist.tracks.map((t) => t.id).toSet();
    final fresh = <Track>[];
    for (final track in tracks) {
      if (seen.add(track.id)) fresh.add(track);
    }
    if (fresh.isEmpty) return (added: 0, skipped: tracks.length);
    final next = [...state];
    next[idx] = playlist.copyWith(
      tracks: [...playlist.tracks, ...fresh],
      updatedAt: DateTime.now(),
    );
    state = next;
    await _persist();
    return (added: fresh.length, skipped: tracks.length - fresh.length);
  }

  Future<bool> removeTrack(String playlistId, String trackId) async {
    await restore();
    final idx = state.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    final playlist = state[idx];
    final tracks = [...playlist.tracks.where((t) => t.id != trackId)];
    if (tracks.length == playlist.tracks.length) return false;
    final next = [...state];
    next[idx] = playlist.copyWith(tracks: tracks, updatedAt: DateTime.now());
    state = next;
    await _persist();
    return true;
  }

  bool contains(String playlistId, String trackId) {
    final p = state.where((p) => p.id == playlistId);
    if (p.isEmpty) return false;
    return p.first.tracks.any((t) => t.id == trackId);
  }
}

final playlistControllerProvider =
    StateNotifierProvider<PlaylistController, List<LocalPlaylist>>((ref) {
  final controller = PlaylistController();
  controller.restore();
  return controller;
});
