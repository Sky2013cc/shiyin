import '../../core/models/lyric.dart';

final RegExp _timeTag = RegExp(r'\[(\d{1,2}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

Lyric parseLrc(String raw, {String source = 'lrc'}) {
  final parsed = <LyricLine>[];
  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final matches = _timeTag.allMatches(line).toList();
    if (matches.isEmpty) continue;
    final text = line.replaceAll(_timeTag, '').trim();
    if (text.isEmpty) continue;
    for (final m in matches) {
      final min = int.tryParse(m.group(1) ?? '0') ?? 0;
      final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
      final fracRaw = m.group(3) ?? '';
      int ms = 0;
      if (fracRaw.isNotEmpty) {
        ms = int.tryParse(fracRaw) ?? 0;
        if (fracRaw.length == 1) {
          ms *= 100;
        } else if (fracRaw.length == 2) {
          ms *= 10;
        }
      }
      parsed.add(LyricLine(
        time: Duration(minutes: min, seconds: sec, milliseconds: ms),
        text: text,
      ));
    }
  }
  parsed.sort((a, b) => a.time.compareTo(b.time));
  return Lyric(source: source, lines: parsed, raw: raw, synced: parsed.isNotEmpty);
}
