import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/ai/ai_service.dart';
import 'package:shiyin/ai/ai_tuning_model.dart';
import 'package:shiyin/features/effects/effects_controller.dart';

void main() {
  test('extractJson strips markdown fences and prose', () {
    const raw = '好的，方案如下：\n```json\n{"keyword":"灵动","gains":[1,2]}\n```\n希望你喜欢';
    final json = AiService.extractJson(raw);
    expect(json, '{"keyword":"灵动","gains":[1,2]}');
  });

  test('AiTuning.fromJson pads/clamps gains and stereo', () {
    final tuning = AiTuning.fromJson({
      'keyword': '清澈',
      'description': '人声更近，高频更通透。',
      'gains': [20, -9, 3, '5'],
      'stereo': 3.4,
      'echo': true,
    }, trackId: 'bilibili:BV1:p1', trackTitle: '测试歌曲');
    expect(tuning.gains.length, 10);
    // gains 钳制与 prompt 声明一致：±6 dB
    expect(tuning.gains.sublist(0, 4), [6, -6, 3, 5]);
    expect(tuning.gains.sublist(4), everyElement(0));
    expect(tuning.stereo, 1.8);
    expect(tuning.echo, isTrue);
    expect(tuning.trackId, 'bilibili:BV1:p1');
  });

  test('buildAfFilter emits equalizer filters only for non-zero bands', () {
    final filter = buildAfFilter(
      gains: [0, 0, 2, 0, 0, 0, 0, 0, 0, -3],
      stereo: 1.2,
      echo: true,
    );
    expect(filter, startsWith('lavfi=['));
    expect(filter, endsWith(']'));
    // 正增益 +2 触发等效负 preamp：各频段整体下移 2dB 防削波，
    // 125Hz 变为 0 被省略，其余 9 段输出，16k 为 g=-5
    expect(RegExp(r'equalizer=').allMatches(filter).length, 9);
    expect(filter, isNot(contains('f=125')));
    expect(filter, contains('g=-5'));
    // Android 的 libmpv 只有 equalizer；声场/回声滤镜会让音频初始化失败
    expect(filter, isNot(contains('extrastereo')));
    expect(filter, isNot(contains('aecho')));
  });

  test('buildAfFilter returns empty string for flat response', () {
    expect(buildAfFilter(gains: List<int>.filled(10, 0)), '');
  });
}
