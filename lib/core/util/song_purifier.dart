import 'dart:convert';

import '../../ai/ai_service.dart';
import '../models/track.dart';
import 'title_parser.dart';

class SongInfo {
  final String title;
  final String artist;

  const SongInfo(this.title, this.artist);

  bool get isUsable => title.trim().isNotEmpty;
}

/// 净化文件名的规则：
/// - 只认标题里明确写出的「歌名 - 歌手」；识别不到歌手就留空（不拿 UP 主名兜底）。
/// - 去掉 B 站标题常见后缀（_哔哩哔哩_bilibili、官方、MV 等噪声）。
/// - 过滤文件系统非法字符。
SongInfo purifyByRules(Track track) {
  final raw = (track.rawTitle ?? track.title).trim();
  var source = raw;
  final page = track.pageTitle?.trim() ?? '';
  if (page.isNotEmpty && !source.contains(page) && track.page > 1) {
    source = '$source $page';
  }
  source = _stripNoise(source);
  final parsed = parseTrackTitle(source, '');
  var title = _cleanTitle(parsed.title);
  var artist = _cleanArtist(parsed.artist);
  if (title.isEmpty) title = _cleanTitle(track.title);
  return SongInfo(title, artist);
}

String _cleanTitle(String title) {
  var t = title.trim();
  t = t.replaceAll(RegExp(r'[_｜|]\s*哔哩哔哩.*$'), '');
  t = t.replaceAll(RegExp(r'[_｜|]\s*bilibili.*$', caseSensitive: false), '');
  t = t.replaceAll(RegExp(r'\s*[\[【(（]\s*(?:MV|Music\s*Video|官方|高音质|无损|Hi-?Res|4K|1080P|完整版)\s*[\]】)）]\s*', caseSensitive: false), ' ');
  t = t.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  t = t.replaceAll(RegExp(r'^[\s\-_–—·.]+|[\s\-_–—·.]+$'), '');
  return _sanitizeFileName(t);
}

String _cleanArtist(String artist) {
  var a = artist.trim();
  if (a.isEmpty) return '';
  // 过长 / 明显不是歌手的片段视为噪声
  if (a.length > 40) return '';
  if (RegExp(r'(?:官方|MV|高音质|无损|完整版|钢琴版|翻唱|cover|纯音乐)', caseSensitive: false).hasMatch(a) &&
      a.length > 12) {
    return '';
  }
  a = a.replaceAll(RegExp(r'\s*[\[【(（].*?[\]】)）]\s*'), ' ').trim();
  a = _sanitizeFileName(a);
  return a;
}

String _stripNoise(String raw) {
  return raw
      .replaceAll(RegExp(r'[_｜|]\s*哔哩哔哩.*$'), '')
      .replaceAll(RegExp(r'[_｜|]\s*bilibili.*$', caseSensitive: false), '')
      .trim();
}

String _sanitizeFileName(String value) {
  var v = value.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ');
  v = v.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  if (v.length > 100) v = v.substring(0, 100).trim();
  return v;
}

/// 下载完成后展示/重命名用的文件名（不含扩展名）。
String buildPurifiedBaseName(SongInfo info, {String? fallbackTitle}) {
  final title = _sanitizeFileName(info.title.trim().isEmpty ? (fallbackTitle ?? '未命名') : info.title);
  final artist = _sanitizeFileName(info.artist.trim());
  if (artist.isEmpty) return title;
  return '$title - $artist';
}

/// AI 净化：只做“整理”，不凭空补歌手。模型给出的歌手必须能在原始标题/UP 主里找到，
/// 否则强制置空（严格约束）。
class PurifierService {
  PurifierService(this._ai);

  final AiService _ai;

  static const String _systemPrompt = '''
你是拾音 App 的音乐文件名整理助手。用户会给出 B 站视频的标题、UP 主名、分P名。
请提取「歌名」与「歌手」：
1. 只输出一个 JSON 对象，不要 markdown 代码块，不要解释：
{"title":"歌名","artist":"歌手"}
2. artist 只有在标题里明确出现歌手信息（如「歌名 - 歌手」「歌名 by 歌手」「【歌手】歌名」）时才能填。
3. 严禁根据你的知识猜测或补全歌手；标题没写就输出 "artist":""。
4. 去掉「官方」「MV」「高音质」「无损」「完整版」「cover」等描述词与表情符号；不要输出 UP 主名当歌手，除非标题里明确标注。
5. title 不能为空；如果实在无法提取，就把原标题去掉噪声后作为 title。''';

  Future<SongInfo> purifyByAi(Track track) async {
    final rawTitle = (track.rawTitle ?? track.title).trim();
    final prompt = '标题：$rawTitle\n'
        'UP 主：${track.uploader ?? ''}\n'
        '分P：${track.pageTitle ?? ''}\n'
        '请输出整理后的 JSON。';
    final content = await _ai.chat(
      systemPrompt: _systemPrompt,
      userPrompt: prompt,
      temperature: 0.1,
    );
    Map<String, dynamic> map;
    try {
      map = _decodeObject(content);
    } catch (_) {
      throw const AiException('AI 返回的文件名无法解析');
    }
    var title = _sanitizeFileName((map['title'] as String? ?? '').trim());
    var artist = _sanitizeFileName((map['artist'] as String? ?? '').trim());
    // 严格校验：歌手必须能在原始标题 / UP 主 / 分P 中出现，否则视为幻觉置空
    final haystack = '$rawTitle ${track.uploader ?? ''} ${track.pageTitle ?? ''}'.toLowerCase();
    if (artist.isNotEmpty && !haystack.contains(artist.toLowerCase())) {
      artist = '';
    }
    if (title.isEmpty) title = purifyByRules(track).title;
    if (title.isEmpty) title = '未命名';
    return SongInfo(title, artist);
  }

  Map<String, dynamic> _decodeObject(String content) {
    var text = content.trim();
    final fenced = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    if (fenced != null) text = fenced.group(1)!.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) text = text.substring(start, end + 1);
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const FormatException('not an object');
  }
}
