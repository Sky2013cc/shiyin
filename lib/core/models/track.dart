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
  final String? localPath;

  /// 视频原始标题 / UP 主名称（净化重命名时作为参考，不参与展示）。
  final String? rawTitle;
  final String? uploader;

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
    this.localPath,
    this.rawTitle,
    this.uploader,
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
    String? localPath,
    String? rawTitle,
    String? uploader,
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
      localPath: localPath ?? this.localPath,
      rawTitle: rawTitle ?? this.rawTitle,
      uploader: uploader ?? this.uploader,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'artist': artist,
        'coverUrl': coverUrl,
        'durationMs': duration?.inMilliseconds,
        'bvid': bvid,
        'aid': aid,
        'cid': cid,
        'page': page,
        'pageTitle': pageTitle,
        'localPath': localPath,
        if (rawTitle != null) 'rawTitle': rawTitle,
        if (uploader != null) 'uploader': uploader,
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: json['id'] as String? ?? '',
        sourceId: json['sourceId'] as String? ?? 'bilibili',
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        coverUrl: json['coverUrl'] as String?,
        duration: json['durationMs'] == null
            ? null
            : Duration(milliseconds: (json['durationMs'] as num).toInt()),
        bvid: json['bvid'] as String?,
        aid: (json['aid'] as num?)?.toInt(),
        cid: (json['cid'] as num?)?.toInt(),
        page: (json['page'] as num?)?.toInt() ?? 1,
        pageTitle: json['pageTitle'] as String?,
        localPath: json['localPath'] as String?,
        rawTitle: json['rawTitle'] as String?,
        uploader: json['uploader'] as String?,
      );

  String get lyricTitle {
    if (pageTitle != null && pageTitle!.trim().isNotEmpty) {
      return '$title ${pageTitle!}';
    }
    return title;
  }
}
