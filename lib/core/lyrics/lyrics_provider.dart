import '../models/lyric.dart';
import '../models/track.dart';

abstract class LyricsProvider {
  String get id;
  Future<Lyric?> fetch(Track track);
}

class LyricsService {
  final List<LyricsProvider> _providers = [];

  void register(LyricsProvider provider) {
    _providers.add(provider);
  }

  List<LyricsProvider> get providers => List.unmodifiable(_providers);

  Future<Lyric?> fetchLyrics(Track track, {String? providerId}) async {
    for (final provider in _providers) {
      if (providerId != null && provider.id != providerId) continue;
      try {
        final lyric = await provider.fetch(track);
        if (lyric != null && !lyric.isEmpty) return lyric;
      } catch (_) {
        // try next provider
      }
    }
    return null;
  }
}
