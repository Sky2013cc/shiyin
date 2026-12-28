import '../../core/models/lyric.dart';

final RegExp _timeTag = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final RegExp _offsetTag =
    RegExp(r'\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);

Lyric parseLrc(String raw, {String source = 'lrc'}) {
  // [offset:] 约定：有效时间 = 标签时间 - offset，正值让歌词提前出现。
  // 文件里有多个 offset 时以最后一个为准，作用于所有行。
  var offsetMs = 0;
  for (final m in _offsetTag.allMatches(raw)) {
    offsetMs = int.tryParse(m.group(1) ?? '') ?? offsetMs;
  }

  final parsed = <(int, LyricLine)>[];
  var order = 0;
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final matches = _timeTag.allMatches(line).toList();
    if (matches.isEmpty) continue;
    // 空文本行保留作间奏清屏标记，UI 会把当前行显示为空白。
    final text = line.replaceAll(_timeTag, '').trim();
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      if (sec >= 60) continue;
      final fracRaw = m.group(3) ?? '';
      var ms = 0;
      if (fracRaw.isNotEmpty) {
        ms = int.tryParse(fracRaw) ?? 0;
        if (fracRaw.length == 1) {
          ms *= 100;
        } else if (fracRaw.length == 2) {
          ms *= 10;
        }
      }
      final tagMs = (min * 60 + sec) * 1000 + ms;
      final effectiveMs = tagMs - offsetMs;
      parsed.add((
        order++,
        LyricLine(
          time: Duration(milliseconds: effectiveMs < 0 ? 0 : effectiveMs),
          text: text,
        ),
      ));
    }
  }
  // Dart 的 sort 不稳定，同时间戳（原文/翻译）用原始下标保序。
  parsed.sort((a, b) {
    final byTime = a.$2.time.compareTo(b.$2.time);
    return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
  });
  final lines = [for (final entry in parsed) entry.$2];
  final hasText = lines.any((l) => l.text.isNotEmpty);
  return Lyric(
    source: source,
    lines: hasText ? lines : const [],
    raw: raw,
    synced: hasText,
  );
}
