class LyricLine {
  final Duration time;
  final String text;
  final String? translation;

  const LyricLine({required this.time, required this.text, this.translation});
}

class Lyric {
  final String source;
  final List<LyricLine> lines;
  final String? raw;
  final bool synced;

  const Lyric({
    required this.source,
    required this.lines,
    this.raw,
    required this.synced,
  });

  bool get isEmpty => lines.isEmpty;
}
