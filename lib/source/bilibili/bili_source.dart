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
  const _AudioCandidate(this.url, this.backups, this.bandwidth, this.qualityId, this.codecs, this.mimeType);

  bool get isLossless =>
      qualityId == 30251 ||
      qualityId == 30250 ||
      codecs.toLowerCase().contains('flac') ||
      mimeType.toLowerCase().contains('flac');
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
      final m = _map(item);
      final bvid = m['bvid'] as String? ?? '';
      if (bvid.isEmpty) continue;
      final rawTitle = m['title'] as String? ?? '';
      final author = m['author'] as String? ?? '';
      final parsed = parseTrackTitle(rawTitle, author);
      tracks.add(Track(
        id: 'bilibili:$bvid:p1',
        sourceId: id,
        title: parsed.title,
        artist: parsed.artist,
        coverUrl: _fixUrl(m['pic'] as String?),
        duration: parseDurationText(m['duration'] as String?),
        bvid: bvid,
        page: 1,
        rawTitle: rawTitle,
        uploader: author,
      ));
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
      final m = _map(item);
      final bvid = m['bvid'] as String? ?? '';
      if (bvid.isEmpty) continue;
      final rawTitle = m['title'] as String? ?? '';
      final owner = _map(m['owner']);
      final author = owner['name'] as String? ?? '';
      final parsed = parseTrackTitle(rawTitle, author);
      final durationSec = (m['duration'] as num?)?.toInt();
      tracks.add(Track(
        id: 'bilibili:$bvid:p1',
        sourceId: id,
        title: parsed.title,
        artist: parsed.artist,
        coverUrl: _fixUrl(m['pic'] as String?),
        duration: durationSec == null ? null : Duration(seconds: durationSec),
        bvid: bvid,
        page: 1,
        rawTitle: rawTitle,
        uploader: author,
      ));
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
      final m = _map(item);
      folders.add(FavoriteFolder(
        id: (m['id'] ?? '').toString(),
        title: m['title'] as String? ?? '未命名收藏夹',
        count: (m['media_count'] as num?)?.toInt() ?? 0,
      ));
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
      final m = _map(item);
      final bvid = m['bvid'] as String? ?? '';
      if (bvid.isEmpty) continue;
      final rawTitle = m['title'] as String? ?? '';
      final upper = _map(m['upper']);
      final author = upper['name'] as String? ?? '';
      final parsed = parseTrackTitle(rawTitle, author);
      final durationSec = (m['duration'] as num?)?.toInt();
      tracks.add(Track(
        id: 'bilibili:$bvid:p1',
        sourceId: id,
        title: parsed.title,
        artist: parsed.artist,
        coverUrl: _fixUrl(m['cover'] as String?),
        duration: durationSec == null ? null : Duration(seconds: durationSec),
        bvid: bvid,
        page: 1,
        rawTitle: rawTitle,
        uploader: author,
      ));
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
    // 新版 nav 接口把大会员信息放在 data.vip 里（type/status），旧字段 vipType/vipStatus 可能为 0
    final vip = _map(data['vip']);
    final vipType = (data['vipType'] as num?)?.toInt() ??
        (data['vip_type'] as num?)?.toInt() ??
        (vip['type'] as num?)?.toInt() ??
        (vip['vipType'] as num?)?.toInt() ??
        0;
    final vipStatus = (data['vipStatus'] as num?)?.toInt() ??
        (data['vip_status'] as num?)?.toInt() ??
        (vip['status'] as num?)?.toInt() ??
        (vip['vipStatus'] as num?)?.toInt() ??
        0;
    return BiliUserInfo(
      mid: (data['mid'] as num?)?.toInt() ?? 0,
      name: data['uname'] as String? ?? '',
      face: _fixUrl(data['face'] as String?) ?? '',
      level: (level['current_level'] as num?)?.toInt() ?? 0,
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
    if (track.cid != null) {
      return (aid: track.aid ?? 0, cid: track.cid!, part: track.pageTitle);
    }
    final json = await client.getJson(
      '/x/web-interface/view',
      query: {'bvid': track.bvid},
    );
    final data = _map(json['data']);
    final aid = (data['aid'] as num?)?.toInt() ?? track.aid ?? 0;
    final pages = _list(data['pages']);
    int cid = 0;
    String? part;
    if (pages.isNotEmpty) {
      final index = (track.page - 1).clamp(0, pages.length - 1);
      final pageMap = _map(pages[index]);
      cid = (pageMap['cid'] as num?)?.toInt() ?? 0;
      part = pageMap['part'] as String?;
    }
    if (cid == 0) {
      cid = (data['cid'] as num?)?.toInt() ?? 0;
    }
    return (aid: aid, cid: cid, part: part);
  }

  @override
  Future<StreamInfo> resolveStream(Track track, {String? qualityPreference}) async {
    final candidates = await _resolveCandidates(track);
    final pref = qualityPreference ?? preferredQuality;
    if (pref.startsWith('id:')) {
      final wantId = int.tryParse(pref.substring(3)) ?? 0;
      final exact = candidates.where((c) => c.qualityId == wantId).toList();
      if (exact.isNotEmpty) {
        return _toStream(exact.first);
      }
    }
    candidates.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    _AudioCandidate chosen = candidates.first;
    if (pref == 'hires' || pref == 'high') {
      final lossless = candidates.where((c) => c.isLossless).toList();
      if (lossless.isNotEmpty) chosen = lossless.first;
    } else if (pref == 'standard') {
      final normal = candidates.where((c) => !c.isLossless).toList();
      if (normal.isNotEmpty) chosen = normal.last;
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
    final ext = chosen.isLossless ? '.flac' : '.m4a';
    return StreamInfo(
      url: chosen.url,
      backupUrls: chosen.backups,
      headers: _playbackHeaders(),
      bandwidth: chosen.bandwidth,
      qualityId: chosen.qualityId,
      qualityLabel: _qualityLabel(chosen.qualityId),
      expiresAt: DateTime.now().add(const Duration(minutes: 20)),
      codecs: chosen.codecs,
      mimeType: chosen.mimeType,
      extension: ext,
    );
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
    _collectAudio(dash['audio'], candidates);
    _collectAudio(dash['flac'], candidates);
    _collectAudio(dash['dolby'], candidates);
    if (candidates.isEmpty) {
      throw const BiliApiException(-1, '没有可用的音频流（可能是付费/充电专属视频）');
    }
    return candidates;
  }

  Map<String, String> _playbackHeaders() {
    final h = <String, String>{
      'User-Agent': BiliClient.desktopUa,
      'Referer': 'https://www.bilibili.com/',
    };
    if (client.session.cookie.isNotEmpty) h['Cookie'] = client.session.cookie;
    return h;
  }

  void _collectAudio(dynamic node, List<_AudioCandidate> out) {
    if (node == null) return;
    if (node is List) {
      for (final item in node) {
        _collectAudio(item, out);
      }
      return;
    }
    if (node is Map) {
      final m = Map<String, dynamic>.from(node);
      final rawUrl = (m['baseUrl'] ?? m['base_url']) as String?;
      final bandwidth = (m['bandwidth'] as num?)?.toInt();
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
          (m['id'] as num?)?.toInt() ?? 0,
          m['codecs'] as String? ?? '',
          (m['mimeType'] ?? m['mime_type']) as String? ?? '',
        ));
        return;
      }
      for (final value in m.values) {
        _collectAudio(value, out);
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
    for (final preferred in ['ai-zh', 'zh-CN', 'zh-Hans', 'zh-Hant', 'ai-en']) {
      for (final item in subtitles) {
        final m = _map(item);
        if (m['lan'] == preferred || m['lan_doc'] == preferred) {
          chosen = m;
          break;
        }
      }
      if (chosen != null) break;
    }
    chosen ??= _map(subtitles.first);
    final rawUrl = chosen['subtitle_url'] as String? ?? '';
    final url = _fixUrl(rawUrl);
    if (url == null || url.isEmpty) return null;
    final text = await client.getText(url, extraHeaders: {'Referer': 'https://www.bilibili.com/'});
    final decoded = jsonDecode(text);
    final body = _list((decoded is Map ? decoded['body'] : null));
    final lines = <LyricLine>[];
    for (final item in body) {
      final m = _map(item);
      final from = (m['from'] as num?)?.toDouble() ?? 0;
      final content = (m['content'] as String? ?? '').trim();
      if (content.isEmpty) continue;
      lines.add(LyricLine(
        time: Duration(milliseconds: (from * 1000).round()),
        text: content,
      ));
    }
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
    final aid = (data['aid'] as num?)?.toInt();
    final pages = _list(data['pages']);
    if (pages.length > 1) {
      final result = <Track>[];
      for (var i = 0; i < pages.length; i++) {
        final m = _map(pages[i]);
        final cid = (m['cid'] as num?)?.toInt();
        final part = m['part'] as String?;
        final pageNo = (m['page'] as num?)?.toInt() ?? (i + 1);
        result.add(track.copyWith(
          id: 'bilibili:${track.bvid}:p$pageNo',
          aid: aid,
          cid: cid,
          page: pageNo,
          pageTitle: part,
        ));
      }
      return result;
    }

    // 单 P 视频：优先把「合集」加入队列，其次相关推荐（最多 15 首）
    final result = <Track>[track];
    final seen = <String>{track.bvid ?? ''};
    final season = _map(data['ugc_season']);
    final sections = _list(season['sections']);
    for (final sec in sections) {
      final episodes = _list(_map(sec)['episodes']);
      for (final ep in episodes) {
        final m = _map(ep);
        final bvid = m['bvid'] as String? ?? '';
        if (bvid.isEmpty || seen.contains(bvid)) continue;
        seen.add(bvid);
        final rawTitle = m['title'] as String? ?? '';
        final arc = _map(m['arc']);
        final owner = _map(m['owner'] ?? arc['author']);
        final author = owner['name'] as String? ?? '';
        final parsed = parseTrackTitle(rawTitle, author);
        result.add(Track(
          id: 'bilibili:$bvid:p1',
          sourceId: id,
          title: parsed.title,
          artist: parsed.artist,
          coverUrl: _fixUrl((m['pic'] ?? arc['pic']) as String?),
          duration: Duration(seconds: (arc['duration'] as num?)?.toInt() ?? 0),
          bvid: bvid,
          aid: (m['aid'] as num?)?.toInt(),
          cid: (m['cid'] as num?)?.toInt(),
          page: 1,
          rawTitle: rawTitle,
          uploader: author,
        ));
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
        final m = _map(item);
        final bvid = m['bvid'] as String? ?? '';
        if (bvid.isEmpty || seen.contains(bvid)) continue;
        seen.add(bvid);
        final rawTitle = m['title'] as String? ?? '';
        final owner = _map(m['owner']);
        final author = owner['name'] as String? ?? '';
        final parsed = parseTrackTitle(rawTitle, author);
        result.add(Track(
          id: 'bilibili:$bvid:p1',
          sourceId: id,
          title: parsed.title,
          artist: parsed.artist,
          coverUrl: _fixUrl(m['pic'] as String?),
          duration: Duration(seconds: (m['duration'] as num?)?.toInt() ?? 0),
          bvid: bvid,
          aid: (m['aid'] as num?)?.toInt(),
          cid: (m['cid'] as num?)?.toInt(),
          page: 1,
          rawTitle: rawTitle,
          uploader: author,
        ));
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
        final m = _map(item);
        final member = _map(m['member']);
        final content = _map(m['content']);
        final text = (content['message'] as String? ?? '').trim();
        if (text.isEmpty) continue;
        out.add(BiliComment(
          user: member['uname'] as String? ?? 'UP 主或网友',
          message: text,
          likes: (m['like'] as num?)?.toInt() ?? 0,
          avatar: _fixUrl(member['avatar'] as String?),
          time: DateTime.fromMillisecondsSinceEpoch(
              ((m['ctime'] as num?)?.toInt() ?? 0) * 1000),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  String _qualityLabel(int id) {
    switch (id) {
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
        return id == 0 ? '自动' : '音质 $id';
    }
  }

  String? _fixUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    return url;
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
