import 'package:dio/dio.dart';
import '../core/lyrics/lrc_parser.dart';
import '../core/lyrics/lyrics_provider.dart';
import '../core/models/lyric.dart';
import '../core/models/track.dart';

class LrclibProvider implements LyricsProvider {
  LrclibProvider({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
            ));

  final Dio _dio;

  @override
  String get id => 'lrclib';

  @override
  Future<Lyric?> fetch(Track track) async {
    final response = await _dio.get<dynamic>(
      'https://lrclib.net/api/search',
      queryParameters: {
        'track_name': track.title,
        'artist_name': track.artist,
      },
      options: Options(headers: {'User-Agent': 'Shiyin/0.1 (https://github.com/Sky2013cc/shiyin)'}),
    );
    final data = response.data;
    if (data is! List || data.isEmpty) return null;
    // 优先选择带同步歌词的条目
    for (final item in data) {
      if (item is! Map) continue;
      final synced = item['syncedLyrics'] as String?;
      if (synced != null && synced.trim().isNotEmpty) {
        final lyric = parseLrc(synced, source: 'lrclib');
        if (!lyric.isEmpty) return lyric;
      }
    }
    for (final item in data) {
      if (item is! Map) continue;
      final plain = item['plainLyrics'] as String?;
      if (plain != null && plain.trim().isNotEmpty) {
        final lines = plain
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        if (lines.isEmpty) continue;
        return Lyric(
          source: 'lrclib',
          lines: [
            for (var i = 0; i < lines.length; i++)
              LyricLine(time: Duration.zero, text: lines[i]),
          ],
          raw: plain,
          synced: false,
        );
      }
    }
    return null;
  }
}
