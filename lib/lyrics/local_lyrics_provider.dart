import 'dart:io';

import '../core/lyrics/lrc_parser.dart';
import '../core/lyrics/lyrics_provider.dart';
import '../core/models/lyric.dart';
import '../core/models/track.dart';

/// 读取离线下载时保存的歌词：
///   1. track.extra['localLyric']
///   2. 音频同目录的 `meta/<id>.lrc`
///   3. 与音频同名的 .lrc
class LocalLyricsProvider implements LyricsProvider {
  @override
  String get id => 'local';

  @override
  Future<Lyric?> fetch(Track track) async {
    final candidates = <String>[];
    final fromExtra = track.extra['localLyric'];
    if (fromExtra != null && fromExtra.isNotEmpty) candidates.add(fromExtra);
    final local = track.localPath;
    if (local != null && local.isNotEmpty) {
      final dir = File(local).parent.path;
      final safe = track.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      candidates.add('$dir/meta/$safe.lrc');
      final dot = local.lastIndexOf('.');
      final base = dot > 0 ? local.substring(0, dot) : local;
      candidates.add('$base.lrc');
    }
    for (final path in candidates) {
      try {
        final f = File(path);
        if (!await f.exists()) continue;
        final raw = await f.readAsString();
        if (raw.trim().isEmpty) continue;
        final lyric = parseLrc(raw, source: 'local');
        if (lyric.isEmpty) {
          final lines = raw
              .split(RegExp(r'\r?\n'))
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .map((e) => LyricLine(time: Duration.zero, text: e))
              .toList();
          return Lyric(source: 'local', lines: lines, raw: raw, synced: false);
        }
        return lyric;
      } catch (_) {}
    }
    return null;
  }
}
