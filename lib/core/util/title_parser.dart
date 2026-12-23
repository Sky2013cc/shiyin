class ParsedTitle {
  final String title;
  final String artist;
  const ParsedTitle(this.title, this.artist);
}

final RegExp _htmlTag = RegExp(r'<[^>]+>');

ParsedTitle parseTrackTitle(String rawTitle, String upperName) {
  var title = rawTitle.replaceAll(_htmlTag, '').trim();
  title = title
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
  title = title.replaceAll(RegExp(r'^[【\[][^】\]]{0,12}[】\]]\s*'), '').trim();
  final separators = [' - ', ' – ', ' — ', '-', '－'];
  for (final sep in separators) {
    final idx = title.indexOf(sep);
    if (idx > 0 && idx < title.length - sep.length) {
      final left = title.substring(0, idx).trim();
      final right = title.substring(idx + sep.length).trim();
      if (left.isNotEmpty && right.isNotEmpty && right.length <= 40) {
        return ParsedTitle(left, right);
      }
    }
  }
  return ParsedTitle(title, upperName.isEmpty ? '未知歌手' : upperName);
}

Duration? parseDurationText(String? text) {
  if (text == null || text.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(text)) {
    final sec = int.tryParse(text);
    return sec == null ? null : Duration(seconds: sec);
  }
  final parts = text.split(':').map((e) => int.tryParse(e) ?? 0).toList();
  if (parts.isEmpty) return null;
  var seconds = 0;
  for (final p in parts) {
    seconds = seconds * 60 + p;
  }
  return Duration(seconds: seconds);
}
