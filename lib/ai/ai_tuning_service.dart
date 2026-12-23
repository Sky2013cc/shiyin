import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/track.dart';
import 'ai_service.dart';
import 'ai_tuning_model.dart';

class AiTuningService {
  AiTuningService(this._ai);

  final AiService _ai;

  static const String _cachePrefix = 'ai_tuning_v1_';

  static const String _systemPrompt = '''
你是拾音 App 的「AI 调音大师」。请根据歌曲信息判断它的风格与情绪，为它设计一套最能发挥特点的均衡器与声场参数。
只输出一个 JSON 对象，不要 markdown 代码块，不要任何解释：
{"keyword":"2~4个汉字的中文调音关键词","description":"两句话中文听感描述，每句不超过24字","gains":[10个整数],"stereo":1.0到1.8的数字,"echo":true或false}
gains 依次对应 31Hz、62Hz、125Hz、250Hz、500Hz、1kHz、2kHz、4kHz、8kHz、16kHz，每个值范围 -6 到 6，单位 dB。''';

  Future<AiTuning> analyze(Track track, {bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = '$_cachePrefix${track.id}';
    if (!force) {
      final cached = prefs.getString(cacheKey);
      if (cached != null && cached.isNotEmpty) {
        try {
          final map = jsonDecode(cached);
          if (map is Map) {
            return AiTuning.fromJson(
              Map<String, dynamic>.from(map),
              trackId: track.id,
              trackTitle: track.title,
            );
          }
        } catch (_) {}
      }
    }

    final duration = track.duration;
    final durationText = duration == null
        ? '未知'
        : '${duration.inMinutes}分${duration.inSeconds % 60}秒';
    final userPrompt = '歌曲：${track.title}\n'
        '歌手 / UP 主：${track.artist}\n'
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
      throw const AiException('AI 返回的调音方案无法解析，请重试');
    }
    final tuning = AiTuning.fromJson(map, trackId: track.id, trackTitle: track.title);
    try {
      await prefs.setString(cacheKey, jsonEncode(tuning.toJson()));
    } catch (_) {}
    return tuning;
  }
}
