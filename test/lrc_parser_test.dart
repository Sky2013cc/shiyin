import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/core/lyrics/lrc_parser.dart';

void main() {
  group('parseLrc offset', () {
    test('正 offset 让歌词提前（有效时间 = 标签时间 - offset）', () {
      final lyric = parseLrc('[offset:500]\n[00:10.00]第一句');
      expect(lyric.lines.single.time, const Duration(milliseconds: 9500));
    });

    test('负 offset 让歌词延后', () {
      final lyric = parseLrc('[offset:-500]\n[00:10.00]第一句');
      expect(lyric.lines.single.time, const Duration(milliseconds: 10500));
    });

    test('多个 offset 以最后一个为准，作用于所有行', () {
      final lyric = parseLrc(
        '[offset:1000]\n[00:05.00]甲\n[offset:2000]\n[00:10.00]乙',
      );
      expect(lyric.lines.map((l) => l.time.inMilliseconds), [3000, 8000]);
    });

    test('offset 把时间推成负数时钳制为 0', () {
      final lyric = parseLrc('[offset:99999]\n[00:01.00]开头');
      expect(lyric.lines.single.time, Duration.zero);
    });
  });

  group('parseLrc 时间标签', () {
    test('分钟支持多位数（长视频/长曲）', () {
      final lyric = parseLrc('[123:04.50]很后面');
      expect(lyric.lines.single.time,
          const Duration(minutes: 123, seconds: 4, milliseconds: 500));
    });

    test('秒数 >= 60 的坏标签跳过，不产生错位行', () {
      final lyric = parseLrc('[00:75.00]坏行\n[00:10.00]好行');
      expect(lyric.lines.map((l) => l.text), ['好行']);
    });

    test('小数位 1/2/3 位都按毫秒正确换算', () {
      final lyric = parseLrc('[00:01.5]a\n[00:02.05]b\n[00:03.005]c');
      expect(lyric.lines.map((l) => l.time.inMilliseconds), [1500, 2050, 3005]);
    });

    test('一行多个时间标签展开为多行', () {
      final lyric = parseLrc('[00:10.00][00:20.00]副歌');
      expect(lyric.lines.map((l) => l.time.inSeconds), [10, 20]);
      expect(lyric.lines.every((l) => l.text == '副歌'), isTrue);
    });

    test('无时间标签的元信息行被忽略', () {
      final lyric = parseLrc('[ti:歌名]\n[ar:歌手]\n[00:01.00]正文');
      expect(lyric.lines.map((l) => l.text), ['正文']);
      expect(lyric.synced, isTrue);
    });
  });

  group('parseLrc 排序与空行', () {
    test('乱序行按时间排序', () {
      final lyric = parseLrc('[00:20.00]乙\n[00:10.00]甲');
      expect(lyric.lines.map((l) => l.text), ['甲', '乙']);
    });

    test('同时间戳保持原始顺序（原文在翻译前）', () {
      final lyric = parseLrc(
        '[00:10.00]原文\n[00:10.00]翻译\n[00:05.00]前一句\n[00:10.00]第三行',
      );
      expect(lyric.lines.map((l) => l.text), ['前一句', '原文', '翻译', '第三行']);
    });

    test('空文本行保留作间奏清屏标记', () {
      final lyric = parseLrc('[00:10.00]唱一句\n[00:15.00]\n[00:20.00]再唱');
      expect(lyric.lines.map((l) => l.text), ['唱一句', '', '再唱']);
      expect(lyric.isEmpty, isFalse);
    });

    test('全部为空文本时返回空歌词而不是一堆清屏行', () {
      final lyric = parseLrc('[00:10.00]\n[00:20.00]   ');
      expect(lyric.isEmpty, isTrue);
      expect(lyric.synced, isFalse);
    });

    test('空输入返回空歌词', () {
      expect(parseLrc('').isEmpty, isTrue);
    });
  });
}
