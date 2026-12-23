class Track {
  final String id;
  final String sourceId;
  final String title;
  final String artist;
  final String? coverUrl;
  final Duration? duration;
  final String? bvid;
  final int? aid;
  final int? cid;
  final int page;
  final String? pageTitle;
  final Map<String, String> extra;

  const Track({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.artist,
    this.coverUrl,
    this.duration,
    this.bvid,
    this.aid,
    this.cid,
    this.page = 1,
    this.pageTitle,
    this.extra = const {},
  });

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? coverUrl,
    Duration? duration,
    int? aid,
    int? cid,
    int? page,
    String? pageTitle,
    Map<String, String>? extra,
  }) {
    return Track(
      id: id ?? this.id,
      sourceId: sourceId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      coverUrl: coverUrl ?? this.coverUrl,
      duration: duration ?? this.duration,
      bvid: bvid,
      aid: aid ?? this.aid,
      cid: cid ?? this.cid,
      page: page ?? this.page,
      pageTitle: pageTitle ?? this.pageTitle,
      extra: extra ?? this.extra,
    );
  }

  String get lyricTitle {
    if (pageTitle != null && pageTitle!.trim().isNotEmpty) {
      return '$title ${pageTitle!}';
    }
    return title;
  }
}
