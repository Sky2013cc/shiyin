import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../ai/ai_tuning_model.dart';

const List<int> kEqBands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

class SoundEffectPreset {
  final String id;
  final String name;
  final String description;
  final String tag;
  final List<int> gains;
  final double stereo;
  final bool echo;

  const SoundEffectPreset({
    required this.id,
    required this.name,
    required this.description,
    this.tag = '',
    required this.gains,
    this.stereo = 1.0,
    this.echo = false,
  });
}

const List<SoundEffectPreset> kSoundEffectPresets = [
  SoundEffectPreset(
    id: 'off',
    name: '原声',
    description: '关闭全部音效，还原音乐本来的声音',
    gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  ),
  SoundEffectPreset(
    id: 'smart',
    name: '智能音效',
    description: '智能匹配最佳音效参数，带来均衡听感',
    tag: '推荐',
    gains: [2, 3, 2, 0, -1, 1, 3, 3, 2, 1],
    stereo: 1.35,
  ),
  SoundEffectPreset(
    id: 'surround3d',
    name: '3D环绕',
    description: '戴上耳机，沉浸式拥抱四方涌来的音乐',
    gains: [1, 2, 1, 0, 0, 1, 2, 2, 3, 2],
    stereo: 1.6,
    echo: true,
  ),
  SoundEffectPreset(
    id: 'vocal',
    name: '清澈人声',
    description: '或低沉或嘹亮或婉转，感受人声之美',
    gains: [-2, -1, 0, 1, 3, 4, 4, 2, 1, 0],
    stereo: 1.15,
  ),
  SoundEffectPreset(
    id: 'hires_vocal',
    name: '高解析人声',
    description: '超强解析力还原甜美歌声与通透高音',
    tag: 'Hi-Res',
    gains: [-1, 0, 0, 1, 2, 4, 5, 4, 3, 2],
    stereo: 1.25,
  ),
  SoundEffectPreset(
    id: 'crystal',
    name: '水晶立体声',
    description: '声场通透纯净，乐器与人声边界清晰',
    gains: [1, 1, 0, 0, 1, 2, 3, 4, 4, 3],
    stereo: 1.5,
  ),
  SoundEffectPreset(
    id: 'surround360',
    name: '360°环绕',
    description: '精密声场扩展，音乐行星常伴左右',
    gains: [2, 3, 2, 0, 0, 0, 2, 3, 3, 2],
    stereo: 1.7,
    echo: true,
  ),
  SoundEffectPreset(
    id: 'bass',
    name: '低音增强',
    description: '饱满低频，节奏感更强',
    gains: [7, 6, 4, 2, 0, 0, 0, 1, 2, 2],
    stereo: 1.1,
  ),
];

class EffectsState {
  final String presetId;
  final List<int> customGains;
  final double customStereo;
  final bool customEcho;
  final AiTuning? aiTuning;

  const EffectsState({
    this.presetId = 'off',
    this.customGains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.customStereo = 1.0,
    this.customEcho = false,
    this.aiTuning,
  });

  SoundEffectPreset get preset => kSoundEffectPresets.firstWhere(
        (p) => p.id == presetId,
        orElse: () => kSoundEffectPresets.first,
      );

  bool get isCustom => presetId == 'custom';
  bool get isAi => presetId == 'ai' && aiTuning != null;

  String get displayName {
    if (isAi) return 'AI 调音大师 · ${aiTuning!.keyword}';
    if (isCustom) return '自定义均衡器';
    return preset.name;
  }

  String get afFilter {
    if (isAi) {
      final t = aiTuning!;
      return buildAfFilter(gains: t.gains, stereo: t.stereo, echo: t.echo);
    }
    if (isCustom) {
      return buildAfFilter(gains: customGains, stereo: customStereo, echo: customEcho);
    }
    final p = preset;
    return buildAfFilter(gains: p.gains, stereo: p.stereo, echo: p.echo);
  }

  EffectsState copyWith({
    String? presetId,
    List<int>? customGains,
    double? customStereo,
    bool? customEcho,
    AiTuning? aiTuning,
    bool clearAi = false,
  }) {
    return EffectsState(
      presetId: presetId ?? this.presetId,
      customGains: customGains ?? this.customGains,
      customStereo: customStereo ?? this.customStereo,
      customEcho: customEcho ?? this.customEcho,
      aiTuning: clearAi ? null : (aiTuning ?? this.aiTuning),
    );
  }
}

/// 供 PlayerController 读取当前滤镜（避免循环依赖）
class AfFilterBus {
  static String current = '';
  static String? aiTrackId;
}

String buildAfFilter({
  required List<int> gains,
  double stereo = 1.0,
  bool echo = false,
}) {
  // Preamp 防削波：有正增益时整体下移最大增益量，等效于在 EQ 前加
  // 负 preamp，避免多频段正增益叠加后削波。不能用 lavfi 的 volume
  // 滤波器做 preamp（见下方注释，Android libmpv 没编译它，写上会让
  // 整条滤镜链初始化失败），所以把补偿折进各频段增益，相对曲线不变。
  var maxGain = 0;
  for (var i = 0; i < kEqBands.length && i < gains.length; i++) {
    if (gains[i] > maxGain) maxGain = gains[i];
  }
  final parts = <String>[];
  for (var i = 0; i < kEqBands.length && i < gains.length; i++) {
    final g = gains[i] - maxGain;
    if (g == 0) continue;
    parts.add('equalizer=f=${kEqBands[i]}:t=q:w=1.4:g=$g');
  }
  // 注意：media_kit Android 自带的 libmpv 只编译了 equalizer 滤波器，
  // extrastereo / aecho / dynaudnorm 都不存在，写上会直接
  // “Audio filter initialized failed!” 并导致整首歌放不出来。
  // 所以声场/回声参数目前只保留在模型里，滤镜链只发 equalizer。
  if (parts.isEmpty) return '';
  return 'lavfi=[${parts.join(',')}]';
}

class EffectsController extends StateNotifier<EffectsState> {
  EffectsController() : super(const EffectsState()) {
    _syncBus();
  }

  static const _key = 'sound_effects_v1';

  void _syncBus() {
    AfFilterBus.current = state.afFilter;
    AfFilterBus.aiTrackId = state.isAi ? state.aiTuning!.trackId : null;
  }

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      final presetId = data['presetId'] as String? ?? 'off';
      final rawGains = data['customGains'];
      var gains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
      if (rawGains is List && rawGains.length == kEqBands.length) {
        gains = rawGains.map((e) => (e as num).toInt().clamp(-12, 12)).toList();
      }
      final rawStereo = data['customStereo'];
      final customStereo = rawStereo is num
          ? rawStereo.toDouble().clamp(1.0, 1.8)
          : 1.0;
      final customEcho = data['customEcho'] == true;
      AiTuning? aiTuning;
      final rawAi = data['aiTuning'];
      if (rawAi is Map) {
        try {
          aiTuning = AiTuning.fromJson(Map<String, dynamic>.from(rawAi));
        } catch (_) {}
      }
      final effectivePreset = (presetId == 'ai' && aiTuning == null) ? 'off' : presetId;
      if (mounted) {
        state = EffectsState(
          presetId: effectivePreset,
          customGains: gains,
          customStereo: customStereo,
          customEcho: customEcho,
          aiTuning: aiTuning,
        );
        _syncBus();
      }
    } catch (_) {}
  }

  Future<void> selectPreset(String id) async {
    if (id == state.presetId && !state.isAi) return;
    state = state.copyWith(
      presetId: id,
      clearAi: id != 'ai',
    );
    _syncBus();
    await _persist();
  }

  Future<void> togglePreset(String id) async {
    await selectPreset(state.presetId == id ? 'off' : id);
  }

  Future<void> setCustomGains(List<int> gains, {double? stereo, bool? echo}) async {
    state = state.copyWith(
      presetId: 'custom',
      customGains: gains.map((g) => g.clamp(-12, 12)).toList(),
      customStereo: stereo ?? state.customStereo,
      customEcho: echo ?? state.customEcho,
      clearAi: true,
    );
    _syncBus();
    await _persist();
  }

  Future<void> applyAiTuning(AiTuning tuning) async {
    state = state.copyWith(
      presetId: 'ai',
      aiTuning: tuning,
    );
    _syncBus();
    await _persist();
  }

  Future<void> clearAiTuning() async {
    if (!state.isAi) return;
    await selectPreset('off');
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          'presetId': state.presetId,
          'customGains': state.customGains,
          'customStereo': state.customStereo,
          'customEcho': state.customEcho,
          'aiTuning': state.aiTuning?.toJson(),
        }),
      );
    } catch (_) {}
  }
}
