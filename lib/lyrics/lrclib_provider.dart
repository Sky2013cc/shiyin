import 'package:dio/dio.dart';
import '../core/lyrics/lrc_parser.dart';
import '../core/lyrics/lyrics_provider.dart';
import '../core/models/lyric.dart';
import '../core/models/track.dart';

class LrclibProvider implements LyricsProvider {
LrclibProvider({Dio? dio})
: _dio = dio??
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

// 按时长差 + 标题/歌手相似度打分排序，避免同名歌、Live 版、
// 翻唱版串词。同步歌词整体优先于纯文本歌词。
final candidates = <({Map<dynamic, dynamic> item, double score})>[];
for (final item in data) {
if (item is! Map) continue;
if (item['instrumental'] == true) continue;
final score = _score(track, item);
if (score == null) continue;
candidates.add((item: item, score: score));
}
candidates.sort((a, b) => b.score.compareTo(a.score));

for (final candidate in candidates) {
final synced = candidate.item['syncedLyrics'];
if (synced is String && synced.trim().isNotEmpty) {
final lyric = parseLrc(synced, source: 'lrclib');
if (!lyric.isEmpty) return lyric;
}
}
for (final candidate in candidates) {
final plain = candidate.item['plainLyrics'];
if (plain is String && plain.trim().isNotEmpty) {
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

/// 返回 null 表示明显不匹配（时长差过大且标题也不够像），直接淘汰。
double? _score(Track track, Map<dynamic, dynamic> item) {
final titleSim = _similarity(
track.title,
item['trackName'] is String? item['trackName'] as String: '',
);
// 歌手经常解析不到，缺失时给中性分，不奖不罚。
final artistSim = track.artist.trim().isEmpty
? 0.5
: _similarity(
track.artist,
item['artistName'] is String? item['artistName'] as String: '',
);

var durationScore = 20.0; // 时长未知时中性
final trackSeconds = track.duration?.inSeconds;
final itemDuration = item['duration'];
final itemSeconds =
itemDuration is num? itemDuration.toDouble(): null;
if (trackSeconds!= null && trackSeconds > 0 && itemSeconds!= null) {
final diff = (trackSeconds - itemSeconds).abs();
if (diff <= 2) {
durationScore = 40;
} else if (diff <= 5) {
durationScore = 34;
} else if (diff <= 10) {
durationScore = 18;
} else if (diff <= 15) {
durationScore = 0;
} else {
// 差 15 秒以上基本是不同版本；标题完全一致时才勉强保留。
if (titleSim < 0.95) return null;
durationScore = -30;
}
}
return titleSim * 40 + artistSim * 20 + durationScore;
}

String _normalize(String value) {
return value
.toLowerCase()
.replaceAll(RegExp(r'[\s\-_·・,，。!！?？:：;；/\\|()（）\[\]「」『』"“”‘’]'), '');
}

/// 0~1 相似度：完全一致 1，包含关系 0.85，其余用二元组 Dice 系数。
double _similarity(String a, String b) {
final na = _normalize(a);
final nb = _normalize(b);
if (na.isEmpty || nb.isEmpty) return 0;
if (na == nb) return 1;
if (na.contains(nb) || nb.contains(na)) return 0.85;
Set<String> bigrams(String s) => {
for (var i = 0; i + 1 < s.length; i++) s.substring(i, i + 2),
};
final ba = bigrams(na);
final bb = bigrams(nb);
if (ba.isEmpty || bb.isEmpty) return 0;
final common = ba.intersection(bb).length;
return 2 * common / (ba.length + bb.length);
}
}
