import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/track.dart';
import 'ai_service.dart';
import 'ai_tuning_model.dart';

class AiTuningService {
  AiTuningService(this._ai);

  final AiService _ai;

  static const String _cachePrefix = 'ai_tuning_v1_';

  /// 缓存索引：trackId -> 缓存时间（毫秒）。注意不能以 _cachePrefix 开头，
  /// 否则会被当成一条调音缓存。
  static const String _cacheIndexKey = 'ai_tuning_index_v1';

  /// 调音缓存有效期：过期后重新分析，避免旧结果永久占用、也跟不上模型变化。
  static const Duration _cacheTtl = Duration(days: 30);

  /// 调音缓存条数上限：超限淘汰最旧的，防止 SharedPreferences 无限膨胀。
  static const int _cacheMaxEntries = 50;

  static const String _systemPrompt = '''
你是拾音 App 的「AI 调音大师」。请根据歌曲信息判断它的风格与情绪，为它设计一套最能发挥特点的均衡器与声场参数。
只输出一个 JSON 对象，不要 markdown 代码块，不要任何解释：
{"keyword":"2~4个汉字的中文调音关键词","description":"两句话中文听感描述，每句不超过24字","gains":[10个整数],"stereo":1.0到1.8的数字,"echo":true或false}
gains 依次对应 31Hz、62Hz、125Hz、250Hz、500Hz、1kHz、2kHz、4kHz、8kHz、16kHz，每个值范围 -6 到 6，单位 dB。''';

  Future<AiTuning> analyze(Track track, {bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!force) {
      final cached = await _readCache(prefs, track);
      if (cached != null) return cached;
    }

    final duration = track.duration;
    final durationText = duration == null
        ? '未知'
        : '${duration.inMinutes}分${duration.inSeconds % 60}秒';
    // 歌名/歌手来自 B 站，可能极长，进 prompt 前先截断。
    final userPrompt = '歌曲：${aiTruncate(track.title.trim(), 80)}\n'
        '歌手 / UP 主：${aiTruncate(track.artist.trim(), 80)}\n'
        '时长：$durationText\n'
        '请为这首歌输出调音 JSON。';

    final content = await _ai.chat(
      systemPrompt: _systemPrompt,
      userPrompt: userPrompt,
      temperature: 0.7,
    );
    Map<String, dynamic> map;
    try {
      map = aiDecodeObject(content);
    } catch (_) {
      throw const AiException('AI 返回的调音方案无法解析，请重试',
          kind: AiErrorKind.parse);
    }
    final tuning = AiTuning.fromJson(map, trackId: track.id, trackTitle: track.title);
    await _writeCache(prefs, tuning);
    return tuning;
  }

  /// 读缓存：新格式为 {"cachedAt": 毫秒, "tuning": {...}}，过期返回 null
  /// 并清掉该条；旧格式（直接存 tuning、无时间戳）迁移为新格式并以
  /// 当前时间起算有效期，避免升级后所有缓存一次性失效白耗配额。
  Future<AiTuning?> _readCache(SharedPreferences prefs, Track track) async {
    final cacheKey = '$_cachePrefix${track.id}';
    final cached = prefs.getString(cacheKey);
    if (cached == null || cached.isEmpty) return null;
    try {
      final decoded = jsonDecode(cached);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final rawTuning = map['tuning'];
      final cachedAt = map['cachedAt'];
      if (rawTuning is Map && cachedAt is num) {
        final age = DateTime.now().millisecondsSinceEpoch - cachedAt.toInt();
        if (age < 0 || age > _cacheTtl.inMilliseconds) {
          await _removeCacheEntry(prefs, track.id);
          return null;
        }
        return AiTuning.fromJson(
          Map<String, dynamic>.from(rawTuning),
          trackId: track.id,
          trackTitle: track.title,
        );
      }
      // 带新格式字段但结构不对的视为损坏，不当旧格式硬解析。
      if (map.containsKey('cachedAt') || map.containsKey('tuning')) {
        return null;
      }
      // 旧格式迁移。
      final tuning = AiTuning.fromJson(
        map,
        trackId: track.id,
        trackTitle: track.title,
      );
      await _writeCache(prefs, tuning);
      return tuning;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(SharedPreferences prefs, AiTuning tuning) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await prefs.setString(
        '$_cachePrefix${tuning.trackId}',
        jsonEncode({'cachedAt': now, 'tuning': tuning.toJson()}),
      );
      final index = _readIndex(prefs);
      // 索引之外的存量缓存（旧版本写入）按最旧处理，优先被淘汰。
      for (final key in prefs.getKeys()) {
        if (key.startsWith(_cachePrefix)) {
          index.putIfAbsent(key.substring(_cachePrefix.length), () => 0);
        }
      }
      index[tuning.trackId] = now;
      // 超限淘汰最旧；刚写入的这条不淘汰。
      final byAge = index.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      var excess = byAge.length - _cacheMaxEntries;
      for (final entry in byAge) {
        if (excess <= 0) break;
        if (entry.key == tuning.trackId) continue;
        await prefs.remove('$_cachePrefix${entry.key}');
        index.remove(entry.key);
        excess--;
      }
      await prefs.setString(_cacheIndexKey, jsonEncode(index));
    } catch (_) {}
  }

  Future<void> _removeCacheEntry(SharedPreferences prefs, String trackId) async {
    try {
      await prefs.remove('$_cachePrefix$trackId');
      final index = _readIndex(prefs)..remove(trackId);
      await prefs.setString(_cacheIndexKey, jsonEncode(index));
    } catch (_) {}
  }

  Map<String, int> _readIndex(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_cacheIndexKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(k.toString(), v is num ? v.toInt() : 0),
      );
    } catch (_) {
      return {};
    }
  }
}
