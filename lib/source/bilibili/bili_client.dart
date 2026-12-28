import 'dart:convert';
import 'package:dio/dio.dart';
import 'bili_session.dart';
import 'bili_wbi_signer.dart';

class BiliApiException implements Exception {
  final int code;
  final String message;
  const BiliApiException(this.code, this.message);

  @override
  String toString() => 'BiliApiException($code): $message';
}

class BiliClient {
  BiliClient()
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 20),
          validateStatus: (_) => true,
        ));

  final Dio _dio;
  BiliSession session = BiliSession.empty;
  String _imgKey = '';
  String _subKey = '';
  String _anonCookie = '';

  /// WBI 密钥每日轮换。记录本进程内真正从 nav 接口取到密钥的时间：
  /// 从持久化 session 恢复的密钥年龄未知（[_wbiFetchedAt] 为 null），
  /// 首次使用时先刷新，避免跨天后一直拿旧密钥签名。
  DateTime? _wbiFetchedAt;
  DateTime? _wbiLastAttemptAt;
  Future<void>? _wbiRefreshFuture;
  Future<void>? _anonCookieFuture;

  /// 匿名指纹代次：登出清指纹时递增，在途的 finger/spi 结果
  /// 属于旧代次，回来后直接丢弃，不把旧指纹写回。
  int _anonCookieGeneration = 0;

  /// 匿名指纹上次获取失败的时间：失败后负缓存一小段时间，
  /// 免得断网/被风控时每个请求都先白打一次 finger/spi。
  DateTime? _anonCookieFailedAt;

  static const Duration _wbiTtl = Duration(hours: 6);
  static const Duration _wbiRetryBackoff = Duration(minutes: 1);
  static const Duration _anonCookieRetryBackoff = Duration(minutes: 1);

  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  void setSession(BiliSession value) {
    // 同一账号的 session 被重复写入时（例如保存设置时带的是旧密钥），
    // 不要把本进程已刷新过的新密钥覆盖回旧的。
    final keepFetchedKeys = value.cookie.isNotEmpty &&
        value.cookie == session.cookie &&
        _wbiFetchedAt != null &&
        _imgKey.isNotEmpty &&
        _subKey.isNotEmpty;
    if (keepFetchedKeys) {
      session = value.copyWith(imgKey: _imgKey, subKey: _subKey);
      return;
    }
    if (value.imgKey != _imgKey || value.subKey != _subKey) {
      _wbiFetchedAt = null;
    }
    // 登出（已登录 -> 空 session）：清掉匿名指纹缓存，下次请求
    // 重新获取，避免登出后继续带着与旧账号关联期间的 buvid。
    // 只清指纹，不动 WBI 密钥等其他状态（密钥由 session 本身带入）。
    if (session.cookie.isNotEmpty && value.cookie.isEmpty) {
      _clearAnonCookie();
    }
    session = value;
    _imgKey = value.imgKey;
    _subKey = value.subKey;
  }

  /// 仅供 B 站 API 域使用的请求头（含完整登录 Cookie）。
  /// 播放 CDN、字幕等非 API 地址必须走 [_headersFor]，不会带 Cookie。
  Map<String, dynamic> get headers => _headersFor('https://api.bilibili.com/');

  /// 按目标地址生成请求头：完整登录 Cookie 只发给确需的 B 站 API 域
  /// （api*.bilibili.com / passport.bilibili.com，且必须 https），
  /// CDN（*.bilivideo.com / *.hdslb.com 等）只给 UA / Referer / Origin。
  /// 调用方在 [extraHeaders] 里塞的 Cookie 对非 API 域同样会被剥掉。
  Map<String, dynamic> _headersFor(
    String url, {
    Map<String, dynamic>? extraHeaders,
  }) {
    final map = <String, dynamic>{
      'User-Agent': desktopUa,
      'Referer': 'https://www.bilibili.com/',
      'Origin': 'https://www.bilibili.com',
      'Accept': 'application/json, text/plain, */*',
    };
    String? extraCookie;
    if (extraHeaders != null) {
      for (final entry in extraHeaders.entries) {
        if (entry.key.toLowerCase() == 'cookie') {
          extraCookie = entry.value?.toString();
        } else {
          map[entry.key] = entry.value;
        }
      }
    }
    final uri = Uri.tryParse(url);
    if (uri != null && _canSendCookie(uri)) {
      final cookie =
          (extraCookie != null && extraCookie.isNotEmpty) ? extraCookie : _mergedCookie();
      if (cookie.isNotEmpty) map['Cookie'] = cookie;
    }
    return map;
  }

  bool _canSendCookie(Uri uri) {
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'api.bilibili.com' ||
        host == 'passport.bilibili.com' ||
        (host.startsWith('api.') && host.endsWith('.bilibili.com'));
  }

  String _mergedCookie() {
    final sessionCookie = session.cookie;
    if (sessionCookie.contains('buvid3=') || _anonCookie.isEmpty) {
      return sessionCookie;
    }
    if (sessionCookie.isEmpty) return _anonCookie;
    return '$sessionCookie; $_anonCookie';
  }

  /// B 站部分接口（如音乐区排行）对没有 buvid3/buvid4 指纹的请求会返回
  /// -352 风控或 -400 请求错误，匿名指纹可从 finger/spi 获取。
  /// 单飞：首页多分区并发请求时只发一次 finger/spi。
  Future<void> _ensureAnonCookie() {
    if (_anonCookie.isNotEmpty || session.cookie.contains('buvid3=')) {
      return Future<void>.value();
    }
    final failedAt = _anonCookieFailedAt;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _anonCookieRetryBackoff) {
      return Future<void>.value();
    }
    final inFlight = _anonCookieFuture;
    if (inFlight != null) return inFlight;
    late Future<void> future;
    future = _fetchAnonCookie().whenComplete(() {
      if (identical(_anonCookieFuture, future)) _anonCookieFuture = null;
    });
    _anonCookieFuture = future;
    return future;
  }

  void _clearAnonCookie() {
    _anonCookieGeneration++;
    _anonCookie = '';
    _anonCookieFailedAt = null;
    _anonCookieFuture = null;
  }

  Future<void> _fetchAnonCookie() async {
    final generation = _anonCookieGeneration;
    try {
      final resp = await _dio.get<dynamic>(
        'https://api.bilibili.com/x/frontend/finger/spi',
        options: Options(headers: {
          'User-Agent': desktopUa,
          'Referer': 'https://www.bilibili.com/',
          'Accept': 'application/json, text/plain, */*',
        }),
      );
      // 请求期间登出清过指纹：旧代次结果丢弃，下次请求重新获取。
      if (generation != _anonCookieGeneration) return;
      final data = resp.data is Map ? (resp.data as Map)['data'] : null;
      if (data is Map) {
        final b3 = data['b_3'] is String ? data['b_3'] as String : '';
        final b4 = data['b_4'] is String ? data['b_4'] as String : '';
        // 没有 buvid3 就不算拿到指纹：只写 b_nut 会让 _anonCookie
        // 非空，之后永远不再重试。按失败处理，走负缓存退避。
        if (b3.isEmpty) {
          _anonCookieFailedAt = DateTime.now();
          return;
        }
        final parts = <String>['buvid3=$b3'];
        if (b4.isNotEmpty) parts.add('buvid4=${Uri.encodeComponent(b4)}');
        parts.add('b_nut=${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
        _anonCookie = parts.join('; ');
        _anonCookieFailedAt = null;
        return;
      }
      _anonCookieFailedAt = DateTime.now();
    } catch (_) {
      if (generation == _anonCookieGeneration) {
        _anonCookieFailedAt = DateTime.now();
      }
    }
  }

  Future<Response<dynamic>> getRaw(
    String url, {
    Map<String, dynamic>? query,
    bool wbi = false,
    Map<String, dynamic>? extraHeaders,
  }) async {
    var q = <String, dynamic>{...?query};
    await _ensureAnonCookie();
    if (wbi) {
      await _ensureWbiKeys();
      q.remove('wts');
      q.remove('w_rid');
      q = BiliWbiSigner.sign(q, imgKey: _imgKey, subKey: _subKey);
    }
    final h = _headersFor(url, extraHeaders: extraHeaders);
    return _dio.get<dynamic>(url, queryParameters: q, options: Options(headers: h));
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
    bool wbi = false,
    String baseUrl = 'https://api.bilibili.com',
  }) async {
    if (!wbi) return _getJsonOnce(path, query: query, wbi: false, baseUrl: baseUrl);
    // 不在这里预调用 _ensureAnonCookie：_ensureWbiKeys 刷新时和
    // getRaw 发请求前都会确保指纹，入口再调一次只是重复劳动。
    await _ensureWbiKeys();
    final usedImgKey = _imgKey;
    final usedSubKey = _subKey;
    try {
      return await _getJsonOnce(path, query: query, wbi: true, baseUrl: baseUrl);
    } on BiliApiException catch (error) {
      if (!_isWbiError(error)) rethrow;
      // 疑似密钥过期/签名被拒：清缓存强制刷新后，用新密钥重签重试一次。
      await _refreshWbiKeysAfterError(usedImgKey, usedSubKey, error);
      return _getJsonOnce(path, query: query, wbi: true, baseUrl: baseUrl);
    }
  }

  Future<Map<String, dynamic>> _getJsonOnce(
    String path, {
    Map<String, dynamic>? query,
    required bool wbi,
    required String baseUrl,
  }) async {
    final response = await getRaw('$baseUrl$path', query: query, wbi: wbi);
    final json = _decodeJson(response);
    _throwIfApiError(response, json);
    if (wbi) {
      // 风控的静默形式：code 0 但 data 只有 v_voucher，按 -352 处理以便自愈重试。
      final data = json['data'];
      if (data is Map &&
          data.isNotEmpty &&
          data.keys.every((key) => key == 'v_voucher')) {
        throw const BiliApiException(-352, '风控校验失败');
      }
    }
    return json;
  }

  /// 取任意 URL 的文本（如字幕 JSON）。Cookie 按 [_headersFor] 的
  /// 白名单决定，字幕 CDN 地址不会拿到登录 Cookie。
  Future<String> getText(String url, {Map<String, dynamic>? extraHeaders}) async {
    final response = await _dio.get<dynamic>(
      url,
      options: Options(
        headers: _headersFor(url, extraHeaders: extraHeaders),
        responseType: ResponseType.plain,
      ),
    );
    final status = response.statusCode ?? 0;
    if (status >= 400) {
      throw BiliApiException(status, 'HTTP $status');
    }
    final data = response.data;
    return data is String ? data : jsonEncode(data);
  }

  /// POST application/x-www-form-urlencoded（B 站写操作接口）。
  Future<Map<String, dynamic>> postForm(
    String path, {
    Map<String, dynamic>? data,
    bool wbi = false,
    String baseUrl = 'https://api.bilibili.com',
  }) async {
    if (!wbi) return _postFormOnce(path, data: data, wbi: false, baseUrl: baseUrl);
    // 同 getJson：指纹由 _ensureWbiKeys / _postFormOnce 内部确保。
    await _ensureWbiKeys();
    final usedImgKey = _imgKey;
    final usedSubKey = _subKey;
    try {
      return await _postFormOnce(path, data: data, wbi: true, baseUrl: baseUrl);
    } on BiliApiException catch (error) {
      // 写操作只对明确的签名/风控错误重试，参数问题不重复提交。
      if (!_isWbiError(error)) rethrow;
      await _refreshWbiKeysAfterError(usedImgKey, usedSubKey, error);
      return _postFormOnce(path, data: data, wbi: true, baseUrl: baseUrl);
    }
  }

  Future<Map<String, dynamic>> _postFormOnce(
    String path, {
    Map<String, dynamic>? data,
    required bool wbi,
    required String baseUrl,
  }) async {
    var body = <String, dynamic>{...?data};
    await _ensureAnonCookie();
    if (wbi) {
      await _ensureWbiKeys();
      body.remove('wts');
      body.remove('w_rid');
      body = BiliWbiSigner.sign(body, imgKey: _imgKey, subKey: _subKey);
    }
    final url = '$baseUrl$path';
    final response = await _dio.post<dynamic>(
      url,
      data: body.map((k, v) => MapEntry(k, '$v')),
      options: Options(
        headers: _headersFor(url),
        contentType: Headers.formUrlEncodedContentType,
      ),
    );
    final json = _decodeJson(response);
    _throwIfApiError(response, json);
    return json;
  }

  /// 是否值得刷新 WBI 密钥后重试。只认明确的风控/签名信号：
  /// -352、v_voucher，或 message 明确指向签名。-400/-403 绝大多数
  /// 是参数/权限问题，换密钥重试只会白打一次请求（写操作还会重复提交）。
  bool _isWbiError(BiliApiException error) {
    if (error.code == -352) return true;
    final message = error.message.toLowerCase();
    return message.contains('v_voucher') ||
        message.contains('wbi') ||
        message.contains('w_rid') ||
        message.contains('签名') ||
        message.contains('signature');
  }

  /// 签名类错误后的强制刷新。若并发的另一个请求已经把密钥换新，
  /// 直接用新密钥重试，不再重复请求 nav；刷新本身失败则抛回原始错误。
  Future<void> _refreshWbiKeysAfterError(
    String usedImgKey,
    String usedSubKey,
    BiliApiException originalError,
  ) async {
    if (_imgKey != usedImgKey || _subKey != usedSubKey) return;
    try {
      await _refreshWbiKeys();
    } catch (_) {
      throw originalError;
    }
  }

  Future<void> _ensureWbiKeys() async {
    final now = DateTime.now();
    final fetchedAt = _wbiFetchedAt;
    final hasKeys = _imgKey.isNotEmpty && _subKey.isNotEmpty;
    if (hasKeys && fetchedAt != null && now.difference(fetchedAt) < _wbiTtl) {
      return;
    }
    // 刚刷新失败过且手里还有旧密钥：退避一小段时间，先用旧密钥，
    // 避免每个请求都去打一次 nav；真被拒时走错误自愈路径强制刷新。
    final lastAttempt = _wbiLastAttemptAt;
    if (hasKeys &&
        lastAttempt != null &&
        now.difference(lastAttempt) < _wbiRetryBackoff) {
      return;
    }
    try {
      await _refreshWbiKeys();
    } catch (_) {
      if (!hasKeys) rethrow;
      // 刷新失败但有旧密钥：先用旧的，签名被拒时还有一次自愈机会。
    }
  }

  /// 单飞刷新：并发调用共享同一个 nav 请求，不重复刷新。
  Future<void> _refreshWbiKeys() {
    final inFlight = _wbiRefreshFuture;
    if (inFlight != null) return inFlight;
    late Future<void> future;
    future = _fetchWbiKeys().whenComplete(() {
      if (identical(_wbiRefreshFuture, future)) _wbiRefreshFuture = null;
    });
    _wbiRefreshFuture = future;
    return future;
  }

  Future<void> _fetchWbiKeys() async {
    _wbiLastAttemptAt = DateTime.now();
    await _ensureAnonCookie();
    const url = 'https://api.bilibili.com/x/web-interface/nav';
    final response = await _dio.get<dynamic>(
      url,
      options: Options(headers: _headersFor(url)),
    );
    final json = _decodeJson(response);
    final navData = json['data'];
    var imgKey = '';
    var subKey = '';
    if (navData is Map) {
      final wbiImg = navData['wbi_img'];
      if (wbiImg is Map) {
        imgKey = _keyFromUrl(wbiImg['img_url'] is String ? wbiImg['img_url'] as String : '');
        subKey = _keyFromUrl(wbiImg['sub_url'] is String ? wbiImg['sub_url'] as String : '');
      }
    }
    // 密钥长度不足时 mixin_key 会被截短、签名必然失败；宁可保留旧密钥
    // 并报错，也不要用残缺密钥覆盖。
    if (imgKey.isEmpty || subKey.isEmpty || imgKey.length + subKey.length < 64) {
      throw const BiliApiException(-1, 'Failed to fetch WBI keys');
    }
    _imgKey = imgKey;
    _subKey = subKey;
    _wbiFetchedAt = DateTime.now();
    session = session.copyWith(imgKey: _imgKey, subKey: _subKey);
  }

  Map<String, dynamic> _decodeJson(Response<dynamic> response) {
    final data = response.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // 落到下面的统一报错
      }
    }
    throw BiliApiException(
      response.statusCode ?? -1,
      'HTTP ${response.statusCode ?? 'error'}',
    );
  }

  void _throwIfApiError(Response<dynamic> response, Map<String, dynamic> json) {
    final code = _intValue(json['code']) ?? -1;
    if (code != 0) {
      final message = json['message'];
      throw BiliApiException(
        code,
        message is String && message.isNotEmpty ? message : 'Request failed',
      );
    }
    final status = response.statusCode ?? 200;
    if (status >= 400) {
      throw BiliApiException(status, 'HTTP $status');
    }
  }

  int? _intValue(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  String _keyFromUrl(String url) {
    if (url.isEmpty) return '';
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    if (segments.isEmpty) return '';
    final name = segments.last;
    final dot = name.indexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}
