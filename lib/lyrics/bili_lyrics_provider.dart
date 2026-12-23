import '../core/lyrics/lyrics_provider.dart';
import '../core/models/lyric.dart';
import '../core/models/track.dart';
import '../source/bilibili/bili_source.dart';

class BiliSubtitleLyricsProvider implements LyricsProvider {
  BiliSubtitleLyricsProvider(this._source);
  final BiliSource _source;

  @override
  String get id => 'bilibili-subtitle';

  @override
  Future<Lyric?> fetch(Track track) async {
    if (track.sourceId != 'bilibili') return null;
    return _source.fetchSubtitleLyric(track);
  }
}
