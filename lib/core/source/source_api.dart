import '../models/stream_info.dart';
import '../models/track.dart';

enum SourceCapability { search, home, favorites, stream, lyrics }

class FavoriteFolder {
  final String id;
  final String title;
  final int count;

  const FavoriteFolder({required this.id, required this.title, required this.count});
}

class HomeSection {
  final String id;
  final String title;
  final List<Track> tracks;

  const HomeSection({required this.id, required this.title, required this.tracks});
}

/// 音源扩展接口：新增平台只需实现本接口并注册到 SourceRegistry。
abstract class MusicSource {
  String get id;
  String get name;
  Set<SourceCapability> get capabilities;

  Future<List<Track>> search(String query, {int page = 1});

  Future<List<HomeSection>> homeSections();

  Future<List<FavoriteFolder>> favoriteFolders();

  Future<List<Track>> favoriteTracks(String folderId, {int page = 1});

  Future<StreamInfo> resolveStream(Track track, {String? qualityPreference});

  /// 把一个视频展开为分P 曲目列表（单 P 返回自身）。
  Future<List<Track>> expandTrack(Track track) async => [track];

  /// 可选的音频流列表（下载时让用户挑选音质）；默认只返回解析后的单个流。
  Future<List<StreamInfo>> availableStreams(Track track) async {
    return [await resolveStream(track)];
  }
}
