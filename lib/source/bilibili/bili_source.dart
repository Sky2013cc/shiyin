import 'dart:convert';
import '../../core/models/lyric.dart';
import '../../core/models/stream_info.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../core/util/title_parser.dart';
import 'bili_client.dart';
import 'bili_user.dart';

class _AudioCandidate {
  final String url;
  final List<String> backups;
  final int bandwidth;
  final int qualityId;
  final String codecs;
  final String mimeType;

  /// 来源节点：'audio' 普通音频 / 'flac' Hi-Res / 'dolby' 杜比全景声。
  final String kind;
  const _AudioCandidate(
    this.url,
    this.backups,
    this.bandwidth,
    this.qualityId,
    this.codecs,
    this.mimeType, {
    this.kind = 'audio',
  });

  /// 杜比全景声（30250，ec-3/ac-3 编码的 mp4 容器），不是 FLAC。
  bool get isDolby {
    final codec = codecs.toLowerCase();
    return kind == 'dolby' ||
        qualityId == 30250 ||
        codec.contains('ec-3') ||
        codec.contains('eac3') ||
        codec.contains('ac-3');
  }

  /// 真正的 FLAC 无损（30251 Hi-Res）。杜比即使带宽高也不能误标 .flac。
  bool get isFlac =>
      !isDolby &&
      (kind == 'flac' ||
          qualityId == 30251 ||
          codecs.toLowerCase().contains('flac') ||
          mimeType.toLowerCase().contains('flac'));

  /// 普通音质档（64K/132K/192K 等 AAC），standard 选档只在这一组里选。
  bool get isStandard => !isFlac && !isDolby;

  String get extension => isFlac ? '.flac' : '.m4a';
}

class BiliSource implements MusicSource {
  BiliSource(this.client);
  final BiliClient client;
  String preferredQuality = 'auto';

  @override
  String get id => 'bilibili';

  @override
  String get name => '哔哩哔哩';

  @override
  Set<SourceCapability> get capabilities => {
        SourceCapability.search,
        SourceCapability.home,
        SourceCapability.favorites,
        SourceCapability.stream,
        SourceCapability.lyrics,
      };

  @override
  Future<List<Track>> search(String query, {int page = 1, int? tids, String? order}) async {
    final json = await client.getJson(
      '/x/web-interface/wbi/search/type',
      query: {
        'search_type': 'video',
        'keyword': query,
        'page': page,
        'page_size': 20,
        if (tids != null) 'tids': tids,
        if (order != null) 'order': order,
      },
      wbi: true,
    );
    final data = _map(json['data']);
    final list = _list(data['result']);
    final tracks = <Track>[];
    for (final item in list) {
      try {
        final m = _map(item);
        final bvid = _str(m['bvid']);
        if (bvid.isEmpty) continue;
        final rawTitle = _str(m['title']);
        final author = _str(m['author']);
        final parsed = parseTrackTitle(rawTitle, author);
        tracks.add(Track(
          id: 'bilibili:$bvid:p1',
          sourceId: id,
          title: parsed.title,
          artist: parsed.artist,
          coverUrl: _fixUrl(_strOrNull(m['pic'])),
          duration: parseDurationText(_strOrNull(m['duration'])),
          bvid: bvid,
          page: 1,
          rawTitle: rawTitle,
          uploader: author,
        ));
      } catch (_) {
        continue; // 单条字段异常只跳过该条，不拖垮整页
      }
    }
    return tracks;
  }

  @override
  Future<List<HomeSection>> homeSections() async {
    // ranking/v2 现在只接受 rid=3（音乐主区），子分区 28/31/59 会返回
    // -400 请求错误；子分区改用带 tids 的 WBI 搜索。
    final sections = await Future.wait<HomeSection?>([
      _safeSection('rank_3', '音乐区热门', () async {
        try {
          return await _ranking(3);
        } catch (_) {
          return _sectionBySearch('音乐', tids: 3, order: 'click');
        }
      }),
      _safeSection('tid_28', '原创音乐',
          () => _sectionBySearch('原创音乐', tids: 28, order: 'click')),
      _safeSection('tid_31', '翻唱',
          () => _sectionBySearch('翻唱', tids: 31, order: 'click')),
      _safeSection('tid_59', '演奏',
          () => _sectionBySearch('演奏', tids: 59, order: 'click')),
    ]);
    final result = sections.whereType<HomeSection>().toList();
    if (result.isEmpty) {
      throw const BiliApiException(-1, '暂时无法获取 B 站音乐内容，稍后再试');
    }
    return result;
  }

  Future<HomeSection?> _safeSection(
    String id,
    String title,
    Future<List<Track>> Function() loader,
  ) async {
    try {
      final tracks = await loader();
      if (tracks.isEmpty) return null;
      return HomeSection(id: id, title: title, tracks: tracks);
    } catch (_) {
      return null;
    }
  }

  Future<List<Track>> _sectionBySearch(
    String keyword, {
    required int tids,
    String order = 'click',
  }) {
    return search(keyword, tids: tids, order: order);
  }

  Future<List<Track>> _ranking(int rid) async {
    final json = await client.getJson(
      '/x/web-interface/ranking/v2',
      query: {'rid': rid, 'type': 'all'},
    );
    final data = _map(json['data']);
    final tracks = <Track>[];
    for (final item in _list(data['list'])) {
      try {
        final m = _map(item);
        final bvid = _str(m['bvid']);
        if (bvid.isEmpty) continue;
        final rawTitle = _str(m['title']);
        final owner = _map(m['owner']);
        final author = _str(owner['name']);
        final parsed = parseTrackTitle(rawTitle, author);
        tracks.add(Track(
          id: 'bilibili:$bvid:p1',
          sourceId: id,
          title: parsed.title,
          artist: parsed.artist,
          coverUrl: _fixUrl(_strOrNull(m['pic'])),
          duration: _durationSeconds(m['duration']),
          bvid: bvid,
          page: 1,
          rawTitle: rawTitle,
          uploader: author,
        ));
      } catch (_) {
        continue;
      }
    }
    return tracks;
  }

  @override
  Future<List<FavoriteFolder>> favoriteFolders() async {
    if (!client.session.isLoggedIn) return const [];
    final json = await client.getJson(
      '/x/v3/fav/folder/created/list-all',
      query: {'up_mid': client.session.dedeUserId},
      wbi: true,
    );
    final data = _map(json['data']);
    final folders = <FavoriteFolder>[];
    for (final item in _list(data['list'])) {
      try {
        final m = _map(item);
        final folderId = _str(m['id']);
        if (folderId.isEmpty) continue;
        folders.add(FavoriteFolder(
          id: folderId,
          title: _str(m['title'], '未命名收藏夹'),
          count: _intOrNull(m['media_count']) ?? 0,
        ));
      } catch (_) {
        continue;
      }
    }
    return folders;
  }

  @override
  Future<List<Track>> favoriteTracks(String folderId, {int page = 1}) async {
    if (!client.session.isLoggedIn) return const [];
    final json = await client.getJson(
      '/x/v3/fav/resource/list',
      query: {
        'media_id': folderId,
        'pn': page,
        'ps': 20,
        'platform': 'web',
      },
      wbi: true,
    );
    final data = _map(json['data']);
    final tracks = <Track>[];
    for (final item in _list(data['medias'])) {
      try {
        final m = _map(item);
        // type：2=视频稿件，12=音频，21=视频合集；只收视频。
        // type 缺失时不误杀，靠下面的 bvid/aid 判断。
        final type = _intOrNull(m['type']);
        if (type != null && type != 2) continue;
        // attr：0=正常，1=其他原因删除，9=UP 主自己删除。
        final attr = _intOrNull(m['attr']);
        if (attr != null && attr != 0) continue;
        final bvid = _str(m['bvid']).isNotEmpty
            ? _str(m['bvid'])
            : _str(m['bv_id']);
        final aid = _intOrNull(m['id']);
        // 缺 bvid 又缺 aid 的条目没法解析播放流，直接过滤。
        if (bvid.isEmpty && (aid == null || aid <= 0)) continue;
        final rawTitle = _str(m['title']);
        // 已失效稿件的占位标题（attr 缺失时的兜底判断）。
        if (rawTitle.trim() == '已失效视频' || rawTitle.trim() == '已失效') {
          continue;
        }
        final upper = _map(m['upper']);
        final author = _str(upper['name']);
        final parsed = parseTrackTitle(rawTitle, author);
        tracks.add(Track(
          id: bvid.isNotEmpty ? 'bilibili:$bvid:p1' : 'bilibili:av$aid:p1',
          sourceId: id,
          title: parsed.title,
          artist: parsed.artist,
          coverUrl: _fixUrl(_strOrNull(m['cover'])),
          duration: _durationSeconds(m['duration']),
          bvid: bvid.isEmpty ? null : bvid,
          aid: (aid != null && aid > 0) ? aid : null,
          page: 1,
          rawTitle: rawTitle,
          uploader: author,
        ));
      } catch (_) {
        continue;
      }
    }
    return tracks;
  }

  /// 当前登录账号的头像、昵称、大会员状态。
  Future<BiliUserInfo> fetchUserInfo() async {
    if (!client.session.isLoggedIn) {
      throw const BiliApiException(-101, '未登录 B 站账号');
    }
    final json = await client.getJson('/x/web-interface/nav');
    final data = _map(json['data']);
    if (data['isLogin'] == false) {
      throw const BiliApiException(-101, 'B 站登录已过期，请重新扫码登录');
    }
    final level = _map(data['level_info']);
    // 新版 nav 接口把大会员信息放在 data.vip 里（type/status），旧字段
    // vipType/vipStatus 可能恒为 0。必须优先信 data.vip，不能让旧字段的
    // 0 用 ?? 短路掉新字段；只有 data.vip 缺字段时才回退旧字段。
    final vip = _map(data['vip']);
    final vipType = _intOrNull(vip['type']) ??
        _intOrNull(vip['vipType']) ??
        _intOrNull(data['vipType']) ??
        _intOrNull(data['vip_type']) ??
        0;
    // 接口原始 status：1 = 大会员有效，0 = 无/已过期，2/3 = 冻结/封禁。
    var rawVipStatus = _intOrNull(vip['status']) ??
        _intOrNull(vip['vipStatus']) ??
        _intOrNull(data['vipStatus']) ??
        _intOrNull(data['vip_status']);
    if (rawVipStatus == null && vipType > 0) {
      // 状态字段全缺失时用到期时间兜底判断是否仍有效。
      final dueMs = _intOrNull(vip['due_date']) ??
          _intOrNull(vip['dueDate']) ??
          _intOrNull(data['vipDueDate']) ??
          _intOrNull(data['vip_due_date']);
      if (dueMs != null && dueMs > DateTime.now().millisecondsSinceEpoch) {
        rawVipStatus = 1;
      }
    }
    // BiliUserInfo.vipStatus 的约定与接口相反：0 = 正常有效，1 = 过期/无效。
    final vipStatus = rawVipStatus == 1 ? 0 : 1;
    return BiliUserInfo(
      mid: _intOrNull(data['mid']) ?? 0,
      name: _str(data['uname']),
      face: _fixUrl(_strOrNull(data['face'])) ?? '',
      level: _intOrNull(level['current_level']) ?? 0,
      vipType: vipType,
      vipStatus: vipStatus,
    );
  }

  /// 把曲目加入 B 站收藏夹（需要登录，带 csrf）。
  Future<void> addToFavorite(Track track, String folderId) async {
    if (!client.session.isLoggedIn) {
      throw const BiliApiException(-101, '请先登录 B 站账号');
    }
    final ids = await _resolveIds(track);
    if (ids.aid == 0) {
      throw const BiliApiException(-1, '无法获取视频 aid');
    }
    await client.postForm(
      '/x/v3/fav/resource/deal',
      data: {
        'rid': ids.aid,
        'type': 2,
        'add_media_ids': folderId,
        'del_media_ids': '',
        'csrf': client.session.biliJct,
      },
    );
  }

  Future<({int aid, int cid, String? part})> _resolveIds(Track track) async {
    final knownAid = track.aid ?? 0;
    if (track.cid != null && knownAid > 0) {
      return (aid: knownAid, cid: track.cid!, part: track.pageTitle);
    }
    if (track.bvid == null || track.bvid!.isEmpty) {
      return (aid: knownAid, cid: track.cid ?? 0, part: track.pageTitle);
    }
    // 已有 cid 但缺 aid 时也要查 view 补 aid，否则收藏/评论必然失败；
    // 查不到时退回已有 cid，保证播放不受影响。
    Map<String, dynamic> data;
    try {
      final json = await client.getJson(
        '/x/web-interface/view',
        query: {'bvid': track.bvid},
      );
      data = _map(json['data']);
    } catch (_) {
      if (track.cid != null) {
        return (aid: knownAid, cid: track.cid!, part: track.pageTitle);
      }
      rethrow;
    }
    final aid = _intOrNull(data['aid']) ?? knownAid;
    if (track.cid != null) {
      return (aid: aid, cid: track.cid!, part: track.pageTitle);
    }
    final pages = _list(data['pages']);
    int cid = 0;
    String? part;
    if (pages.isNotEmpty) {
      final index = (track.page - 1).clamp(0, pages.length - 1);
      final pageMap = _map(pages[index]);
      cid = _intOrNull(pageMap['cid']) ?? 0;
      part = _strOrNull(pageMap['part']);
    }
    if (cid == 0) {
      cid = _intOrNull(data['cid']) ?? 0;
    }
    return (aid: aid, cid: cid, part: part);
  }

  @override
  Future<StreamInfo> resolveStream(Track track, {String? qualityPreference}) async {
    final candidates = await _resolveCandidates(track);
    final pref = qualityPreference ?? preferredQuality;
    candidates.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    if (pref.startsWith('id:')) {
      final wantId = int.tryParse(pref.substring(3)) ?? 0;
      // 同一 qualityId 可能有多个 codec，取带宽最高的一个。
      final exact = candidates.where((c) => c.qualityId == wantId).toList();
      if (exact.isNotEmpty) {
        return _toStream(exact.first);
      }
    }
    _AudioCandidate chosen = candidates.first;
    if (pref == 'hires' || pref == 'high') {
      // Hi-Res 优先真 FLAC，其次杜比，最后才退回最高码率普通档。
      final flac = candidates.where((c) => c.isFlac).toList();
      final dolby = candidates.where((c) => c.isDolby).toList();
      if (flac.isNotEmpty) {
        chosen = flac.first;
      } else if (dolby.isNotEmpty) {
        chosen = dolby.first;
      }
    } else if (pref == 'standard') {
      // 标准音质 = 普通档（非 FLAC / 非杜比）里带宽最高的一档，
      // 例如 192K，而不是最低的 64K。没有普通档时退回最高码率可用流。
      final normal = candidates.where((c) => c.isStandard).toList();
      if (normal.isNotEmpty) chosen = normal.first;
    }
    return _toStream(chosen);
  }

  @override
  Future<List<StreamInfo>> availableStreams(Track track) async {
    final candidates = await _resolveCandidates(track);
    candidates.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    // 同一 qualityId 可能有多个 codec，只保留带宽最高的一个
    final seen = <int>{};
    final out = <StreamInfo>[];
    for (final c in candidates) {
      if (!seen.add(c.qualityId)) continue;
      out.add(_toStream(c));
    }
    return out;
  }

  StreamInfo _toStream(_AudioCandidate chosen) {
    return StreamInfo(
      url: chosen.url,
      backupUrls: chosen.backups,
      headers: _playbackHeaders(),
      bandwidth: chosen.bandwidth,
      qualityId: chosen.qualityId,
      qualityLabel: _qualityLabel(chosen),
      expiresAt: _streamExpiresAt(chosen),
      codecs: chosen.codecs,
      mimeType: chosen.mimeType,
      // 只有真 FLAC 用 .flac；杜比是 mp4 容器，用 .m4a，不能误标。
      extension: chosen.extension,
    );
  }

  /// 播放流过期时间：优先解析 CDN URL 的 `deadline` 参数（Unix 秒，
  /// 偶见毫秒），主 URL 与备用 URL 取最早的一个；解析不到才用
  /// 20 分钟硬编码兜底。返回时提前扣掉安全边距，临近过期即视为
  /// 需刷新，避免播到一半链接失效才发现。deadline 已过期时原样
  /// 返回过去的时间（调用方据此判定需刷新），不伪造新过期时间。
  DateTime _streamExpiresAt(_AudioCandidate chosen) {
    DateTime? earliest;
    for (final url in [chosen.url, ...chosen.backups]) {
      final deadline = _deadlineFromUrl(url);
      if (deadline != null &&
          (earliest == null || deadline.isBefore(earliest))) {
        earliest = deadline;
      }
    }
    const safetyMargin = Duration(seconds: 60);
    if (earliest != null) return earliest.subtract(safetyMargin);
    return DateTime.now().add(const Duration(minutes: 20));
  }

  DateTime? _deadlineFromUrl(String url) {
    final raw = Uri.tryParse(url)?.queryParameters['deadline'];
    if (raw == null || raw.isEmpty) return null;
    final value = int.tryParse(raw);
    if (value == null || value <= 0) return null;
    // 13 位是毫秒，10 位是秒；其余量级视为不可信。
    if (value >= 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value >= 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000);
    }
    return null;
  }

  /// 只取 DASH 音频流（不下载视频轨，省流量），返回所有可用音质。
  Future<List<_AudioCandidate>> _resolveCandidates(Track track) async {
    final ids = await _resolveIds(track);
    if (ids.cid == 0) {
      throw const BiliApiException(-1, '无法获取视频 cid');
    }
    final json = await client.getJson(
      '/x/player/wbi/playurl',
      query: {
        if (track.bvid != null && track.bvid!.isNotEmpty) 'bvid': track.bvid,
        if (ids.aid > 0) 'avid': ids.aid,
        'cid': ids.cid,
        'fnval': 4048,
        'fnver': 0,
        'qn': 127,
        'fourk': 1,
      },
      wbi: true,
    );
    final data = _map(json['data']);
    final dash = _map(data['dash']);
    final candidates = <_AudioCandidate>[];
    _collectAudio(dash['audio'], candidates, kind: 'audio');
    _collectAudio(dash['flac'], candidates, kind: 'flac');
    _collectAudio(dash['dolby'], candidates, kind: 'dolby');
    if (candidates.isEmpty) {
      throw const BiliApiException(-1, '没有可用的音频流（可能是付费/充电专属视频）');
    }
    return candidates;
  }

  /// 播放/下载 CDN 只需要 UA + Referer。完整登录 Cookie（SESSDATA 等）
  /// 绝不能发给 CDN 域名，播放地址本身已带签名参数。
  Map<String, String> _playbackHeaders() {
    return const <String, String>{
      'User-Agent': BiliClient.desktopUa,
      'Referer': 'https://www.bilibili.com/',
    };
  }

  void _collectAudio(dynamic node, List<_AudioCandidate> out, {required String kind}) {
    if (node == null) return;
    if (node is List) {
      for (final item in node) {
        _collectAudio(item, out, kind: kind);
      }
      return;
    }
    if (node is Map) {
      final m = Map<String, dynamic>.from(node);
      final rawUrlValue = m['baseUrl'] ?? m['base_url'];
      final rawUrl = rawUrlValue is String ? rawUrlValue : null;
      final bandwidth = _intOrNull(m['bandwidth']);
      if (rawUrl != null && rawUrl.isNotEmpty && bandwidth != null && bandwidth > 0) {
        final backups = <String>[];
        final rawBackups = m['backupUrl'] ?? m['backup_url'];
        if (rawBackups is List) {
          for (final b in rawBackups) {
            if (b is String && b.isNotEmpty) backups.add(_fixUrl(b)!);
          }
        }
        out.add(_AudioCandidate(
          _fixUrl(rawUrl)!,
          backups,
          bandwidth,
          _intOrNull(m['id']) ?? 0,
          m['codecs'] is String ? m['codecs'] as String : '',
          (m['mimeType'] ?? m['mime_type']) is String
              ? (m['mimeType'] ?? m['mime_type']) as String
              : '',
          kind: kind,
        ));
        return;
      }
      for (final value in m.values) {
        _collectAudio(value, out, kind: kind);
      }
    }
  }

  Future<Lyric?> fetchSubtitleLyric(Track track) async {
    final ids = await _resolveIds(track);
    if (ids.cid == 0) return null;
    final json = await client.getJson(
      '/x/player/wbi/v2',
      query: {
        if (track.bvid != null && track.bvid!.isNotEmpty) 'bvid': track.bvid,
        if (ids.aid > 0) 'aid': ids.aid,
        'cid': ids.cid,
      },
      wbi: true,
    );
    final data = _map(json['data']);
    final subtitle = _map(data['subtitle']);
    final subtitles = _list(subtitle['subtitles']);
    if (subtitles.isEmpty) return null;
    Map<String, dynamic>? chosen;
    // 官方字幕优先，AI 字幕只作兜底（音乐视频上 AI 准确率通常更差）。
    for (final preferred in ['zh-CN', 'zh-Hans', 'zh-Hant', 'zh', 'ai-zh', 'ai-en']) {
      for (final item in subtitles) {
        final m = _map(item);
        if (_strOrNull(m['lan']) == preferred ||
            _strOrNull(m['lan_doc']) == preferred) {
          chosen = m;
          break;
        }
      }
      if (chosen != null) break;
    }
    chosen ??= _map(subtitles.first);
    final url = _fixUrl(_strOrNull(chosen['subtitle_url']));
    if (url == null || url.isEmpty) return null;
    // 字幕 URL 是 CDN 地址：getText 只对 B 站 API 域带 Cookie，这里只给 Referer。
    final text = await client.getText(url, extraHeaders: {'Referer': 'https://www.bilibili.com/'});
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      return null; // 字幕地址返回 HTML 错误页等非 JSON 内容时不抛异常
    }
    final body = _list((decoded is Map ? decoded['body'] : null));
    final parsed = <(int, LyricLine)>[];
    var order = 0;
    for (final item in body) {
      try {
        final m = _map(item);
        final from = _doubleOrNull(m['from']);
        final content = _str(m['content']).trim();
        if (content.isEmpty || from == null || from < 0 || !from.isFinite) {
          continue;
        }
        parsed.add((
          order++,
          LyricLine(
            time: Duration(milliseconds: (from * 1000).round()),
            text: content,
          ),
        ));
      } catch (_) {
        continue;
      }
    }
    // 字幕行不保证有序；同时间戳用原始下标保序。
    parsed.sort((a, b) {
      final byTime = a.$2.time.compareTo(b.$2.time);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    final lines = [for (final entry in parsed) entry.$2];
    if (lines.isEmpty) return null;
    return Lyric(source: 'bilibili-subtitle', lines: lines, raw: text, synced: true);
  }

  @override
  Future<List<Track>> expandTrack(Track track) async {
    if (track.sourceId != id || track.bvid == null || track.bvid!.isEmpty) {
      return [track];
    }
    final json = await client.getJson(
      '/x/web-interface/view',
      query: {'bvid': track.bvid},
    );
    final data = _map(json['data']);
    final aid = _intOrNull(data['aid']);
    final pages = _list(data['pages']);
    if (pages.length > 1) {
      final result = <Track>[];
      for (var i = 0; i < pages.length; i++) {
        try {
          final m = _map(pages[i]);
          final cid = _intOrNull(m['cid']);
          final part = _strOrNull(m['part']);
          final pageNo = _intOrNull(m['page']) ?? (i + 1);
          // 每 P 用自己的时长（缺失为 null，不能用整视频时长冒充；
          // copyWith 无法把 duration 置空，所以手动构造）。
          result.add(Track(
            id: 'bilibili:${track.bvid}:p$pageNo',
            sourceId: track.sourceId,
            title: track.title,
            artist: track.artist,
            coverUrl: track.coverUrl,
            duration: _durationSeconds(m['duration']),
            bvid: track.bvid,
            aid: aid,
            cid: cid,
            page: pageNo,
            pageTitle: part,
            extra: track.extra,
            localPath: track.localPath,
            rawTitle: track.rawTitle,
            uploader: track.uploader,
          ));
        } catch (_) {
          continue;
        }
      }
      if (result.isNotEmpty) return result;
      return [track];
    }

    // 单 P 视频：优先把「合集」加入队列，其次相关推荐（最多 15 首）
    final result = <Track>[track];
    final seen = <String>{track.bvid ?? ''};
    final season = _map(data['ugc_season']);
    final sections = _list(season['sections']);
    for (final sec in sections) {
      final episodes = _list(_map(sec)['episodes']);
      for (final ep in episodes) {
        try {
          final m = _map(ep);
          final bvid = _str(m['bvid']);
          if (bvid.isEmpty || seen.contains(bvid)) continue;
          seen.add(bvid);
          final rawTitle = _str(m['title']);
          final arc = _map(m['arc']);
          final owner = _map(m['owner'] ?? arc['author']);
          final author = _str(owner['name']);
          final parsed = parseTrackTitle(rawTitle, author);
          result.add(Track(
            id: 'bilibili:$bvid:p1',
            sourceId: id,
            title: parsed.title,
            artist: parsed.artist,
            coverUrl: _fixUrl(_strOrNull(m['pic']) ?? _strOrNull(arc['pic'])),
            duration: _durationSeconds(arc['duration'] ?? m['duration']),
            bvid: bvid,
            aid: _intOrNull(m['aid']) ?? _intOrNull(arc['aid']),
            cid: _intOrNull(m['cid']) ?? _intOrNull(arc['cid']),
            page: 1,
            rawTitle: rawTitle,
            uploader: author,
          ));
        } catch (_) {
          continue;
        }
        if (result.length >= 30) break;
      }
      if (result.length >= 30) break;
    }
    if (result.length > 1) return result;

    try {
      final related = await client.getJson(
        '/x/web-interface/archive/related',
        query: {'bvid': track.bvid},
      );
      final list = _list(related['data']);
      for (final item in list) {
        try {
          final m = _map(item);
          final bvid = _str(m['bvid']);
          if (bvid.isEmpty || seen.contains(bvid)) continue;
          seen.add(bvid);
          final rawTitle = _str(m['title']);
          final owner = _map(m['owner']);
          final author = _str(owner['name']);
          final parsed = parseTrackTitle(rawTitle, author);
          result.add(Track(
            id: 'bilibili:$bvid:p1',
            sourceId: id,
            title: parsed.title,
            artist: parsed.artist,
            coverUrl: _fixUrl(_strOrNull(m['pic'])),
            duration: _durationSeconds(m['duration']),
            bvid: bvid,
            aid: _intOrNull(m['aid']),
            cid: _intOrNull(m['cid']),
            page: 1,
            rawTitle: rawTitle,
            uploader: author,
          ));
        } catch (_) {
          continue;
        }
        if (result.length >= 16) break;
      }
    } catch (_) {}
    return result;
  }

  /// 视频评论（播放页「评论」分栏用）。
  Future<List<BiliComment>> fetchComments(Track track, {int page = 1}) async {
    try {
      final ids = await _resolveIds(track);
      if (ids.aid <= 0) return const [];
      final json = await client.getJson(
        '/x/v2/reply',
        query: {'type': 1, 'oid': ids.aid, 'sort': 2, 'ps': 20, 'pn': page},
      );
      final data = _map(json['data']);
      final replies = _list(data['replies']);
      final out = <BiliComment>[];
      for (final item in replies) {
        try {
          final m = _map(item);
          final member = _map(m['member']);
          final content = _map(m['content']);
          final text = _str(content['message']).trim();
          if (text.isEmpty) continue;
          out.add(BiliComment(
            user: _str(member['uname'], 'UP 主或网友'),
            message: text,
            likes: _intOrNull(m['like']) ?? 0,
            avatar: _fixUrl(_strOrNull(member['avatar'])),
            time: DateTime.fromMillisecondsSinceEpoch(
                (_intOrNull(m['ctime']) ?? 0) * 1000),
          ));
        } catch (_) {
          continue;
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  String _qualityLabel(_AudioCandidate candidate) {
    if (candidate.isFlac) return 'Hi-Res';
    if (candidate.isDolby) return '杜比全景声';
    switch (candidate.qualityId) {
      case 30216:
        return '64K';
      case 30232:
        return '132K';
      case 30280:
        return '192K';
      case 30250:
        return '杜比全景声';
      case 30251:
        return 'Hi-Res';
      default:
        return candidate.qualityId == 0 ? '自动' : '音质 ${candidate.qualityId}';
    }
  }

  String? _fixUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    if (url.startsWith('http://')) return 'https://${url.substring(7)}';
    return url;
  }

  /// 接口字段类型不稳定（id 时而 int 时而 string），统一安全转换，
  /// 避免硬 cast 抛 TypeError 拖垮整页。
  String? _strOrNull(dynamic value) {
    if (value is String) return value;
    if (value is num) return value.toString();
    return null;
  }

  String _str(dynamic value, [String fallback = '']) =>
      _strOrNull(value) ?? fallback;

  int? _intOrNull(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value) ?? double.tryParse(value)?.toInt();
    }
    return null;
  }

  double? _doubleOrNull(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  /// 秒数时长；缺失或非正数返回 null（UI 对 null 显示为空，不显示 0:00）。
  Duration? _durationSeconds(dynamic value) {
    final seconds = _intOrNull(value);
    if (seconds == null || seconds <= 0) return null;
    return Duration(seconds: seconds);
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return const {};
  }

  List<dynamic> _list(dynamic value) {
    if (value is List) return value;
    return const [];
  }
}


/// 一条 B 站视频评论。
class BiliComment {
  final String user;
  final String message;
  final int likes;
  final String? avatar;
  final DateTime time;

  const BiliComment({
    required this.user,
    required this.message,
    required this.likes,
    this.avatar,
    required this.time,
  });
}
