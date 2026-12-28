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
        if (extra.isNotEmpty) 'extra': extra,
        if (rawTitle != null) 'rawTitle': rawTitle,
        if (uploader != null) 'uploader': uploader,
      };

  factory Track.fromJson(Map<String, dynamic> json) => Track(
        id: _strOrNull(json['id']) ?? '',
        sourceId: _strOrNull(json['sourceId']) ?? 'bilibili',
        title: _strOrNull(json['title']) ?? '',
        artist: _strOrNull(json['artist']) ?? '',
        coverUrl: _strOrNull(json['coverUrl']),
        duration: _intOrNull(json['durationMs']) == null
            ? null
            : Duration(milliseconds: _intOrNull(json['durationMs'])!),
        bvid: _strOrNull(json['bvid']),
        aid: _intOrNull(json['aid']),
        cid: _intOrNull(json['cid']),
        page: _intOrNull(json['page']) ?? 1,
        pageTitle: _strOrNull(json['pageTitle']),
        // 旧数据没有 extra 字段时为空；只接受 String 键值，坏数据跳过。
        extra: _extraFromJson(json['extra']),
        localPath: _strOrNull(json['localPath']),
        rawTitle: _strOrNull(json['rawTitle']),
        uploader: _strOrNull(json['uploader']),
      );

  static String? _strOrNull(dynamic value) =>
      value is String ? value : (value is num ? value.toString() : null);

  static int? _intOrNull(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value) ?? double.tryParse(value)?.toInt();
    }
    return null;
  }

  static Map<String, String> _extraFromJson(dynamic value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  String get lyricTitle {
    if (pageTitle != null && pageTitle!.trim().isNotEmpty) {
      return '$title ${pageTitle!}';
    }
    return title;
  }
}
