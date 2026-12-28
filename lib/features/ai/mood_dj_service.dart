import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../ai/ai_service.dart';

class MoodPlaylist {
  final String mood;
  final String title;
  final String description;
  final List<Track> tracks;
  final bool aiUsed;

  /// 未使用 AI 编排（兜底）时给用户看的原因；AI 正常编排时为 null。
  final String? fallbackNotice;

  const MoodPlaylist({
    required this.mood,
    required this.title,
    required this.description,
    required this.tracks,
    required this.aiUsed,
    this.fallbackNotice,
  });
}

class MoodDjService {
  MoodDjService(this._ai, this._source);

  final AiService _ai;
  final MusicSource _source;

  static const Map<String, List<String>> moods = {
    '治愈': ['治愈 纯音乐', '治愈 日系 歌曲', '温柔 轻音乐'],
    '开心': ['快乐 流行歌曲', '元气 日系', '轻快 英文歌'],
    '安静': ['安静 轻音乐', '民谣 安静', '钢琴 纯音乐'],
    '深夜': ['深夜 emo', '夜晚 慢歌', '失眠 治愈 音乐'],
    '热血': ['燃曲 ACG', '热血 战斗 BGM', '运动 燃 歌曲'],
    '放空': ['放空 纯音乐', '氛围 音乐', 'lo-fi 轻音乐'],
    'emo': ['emo 歌曲', '伤感 慢歌', '失恋 歌曲'],
    '专注': ['专注 学习 音乐', '轻音乐 专注', 'lo-fi 学习'],
  };

  static List<String> get moodLabels => moods.keys.toList();

  static const String _systemPrompt = '''
你是拾音 App 的「情绪音乐师」。用户会告诉你此刻的心情，并给出一份来自 B 站音乐区的候选歌曲列表（带编号）。
请从候选列表中挑选 8~12 首最贴合用户情绪的歌，编排成一份歌单。
只输出一个 JSON 对象，不要 markdown 代码块，不要解释：
{"title":"歌单名，中文，6~12个字","description":"两句推荐语，中文，每句不超过26字，语气自然不油腻","picks":[候选编号的整数数组]}
picks 只能使用候选列表中出现的编号，不要编造列表之外的歌曲。''';

  Future<MoodPlaylist> generate({required String mood, String note = ''}) async {
    final queries = moods[mood] ?? const ['治愈 音乐', '轻音乐 纯音乐'];
    final results = await Future.wait(queries.map((q) async {
      try {
        return await _source.search(q);
      } catch (_) {
        return <Track>[];
      }
    }));

    final seen = <String>{};
    final candidates = <Track>[];
    for (final list in results) {
      for (final track in list) {
        if (seen.add(track.id)) candidates.add(track);
        if (candidates.length >= 30) break;
      }
      if (candidates.length >= 30) break;
    }
    if (candidates.isEmpty) {
      throw const AiException('没有找到合适的歌曲，请稍后再试');
    }

    MoodPlaylist fallbackWith(String notice) => MoodPlaylist(
          mood: mood,
          title: '$mood时刻',
          description: '按「$mood」为你挑了一组来自 B 站的歌。',
          tracks: candidates.take(12).toList(),
          aiUsed: false,
          fallbackNotice: notice,
        );

    final lines = <String>[];
    for (var i = 0; i < candidates.length; i++) {
      final t = candidates[i];
      lines.add('$i. ${_short(t.title)} — ${_short(t.artist)}');
    }
    // 心情/补充是用户输入，进 prompt 前截断，防超长请求。
    final trimmedNote = aiTruncate(note.trim(), 200);
    final userPrompt = '我的心情：${aiTruncate(mood.trim(), 20)}'
        '${trimmedNote.isEmpty ? '' : '\n补充：$trimmedNote'}'
        '\n\n候选歌曲（编号. 歌名 — 歌手）：\n${lines.join('\n')}'
        '\n\n请输出歌单 JSON。';

    try {
      final content = await _ai.chat(
        systemPrompt: _systemPrompt,
        userPrompt: userPrompt,
        temperature: 0.7,
      );
      final map = aiDecodeObject(content);
      final title = (map['title'] as String? ?? '').trim();
      final description = (map['description'] as String? ?? '').trim();
      final picks = map['picks'];
      final tracks = <Track>[];
      final used = <int>{};
      if (picks is List) {
        for (final raw in picks) {
          int? index;
          if (raw is num) index = raw.toInt();
          if (raw is String) index = int.tryParse(raw.trim());
          if (index != null &&
              index >= 0 &&
              index < candidates.length &&
              used.add(index)) {
            tracks.add(candidates[index]);
          }
          if (tracks.length >= 15) break;
        }
      }
      if (tracks.length < 3) {
        return fallbackWith('AI 挑选的有效歌曲太少，已按搜索结果为你生成这组歌（未使用 AI 编排）。');
      }
      return MoodPlaylist(
        mood: mood,
        title: title.isEmpty ? '$mood时刻' : title,
        description: description.isEmpty
            ? '按「$mood」为你挑了一组来自 B 站的歌。'
            : description,
        tracks: tracks,
        aiUsed: true,
      );
    } on AiException catch (e) {
      // 按错误类型说明兜底原因，不装作 AI 编排成功。
      final reason = switch (e.kind) {
        AiErrorKind.quota => 'AI 点数不足或请求过于频繁',
        AiErrorKind.network => '连不上 AI 服务（网络问题）',
        AiErrorKind.parse => 'AI 返回的内容无法解析',
        AiErrorKind.auth => 'AI 密钥已失效，请重新注册',
        AiErrorKind.unknown => e.message,
      };
      return fallbackWith('$reason，已按搜索结果为你生成这组歌（未使用 AI 编排）。');
    } on FormatException {
      return fallbackWith('AI 返回的内容无法解析，已按搜索结果为你生成这组歌（未使用 AI 编排）。');
    } catch (_) {
      return fallbackWith('AI 暂未响应，已按搜索结果为你生成这组歌（未使用 AI 编排）。');
    }
  }

  static String _short(String s) => aiTruncate(s, 36);
}
