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

  static const String desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  void setSession(BiliSession value) {
    session = value;
    _imgKey = value.imgKey;
    _subKey = value.subKey;
  }

  Map<String, dynamic> get headers {
    final map = <String, dynamic>{
      'User-Agent': desktopUa,
      'Referer': 'https://www.bilibili.com/',
      'Origin': 'https://www.bilibili.com',
      'Accept': 'application/json, text/plain, */*',
    };
    final cookie = _mergedCookie();
    if (cookie.isNotEmpty) map['Cookie'] = cookie;
    return map;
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
  Future<void> _ensureAnonCookie() async {
    if (_anonCookie.isNotEmpty || session.cookie.contains('buvid3=')) return;
    try {
      final resp = await _dio.get<dynamic>(
        'https://api.bilibili.com/x/frontend/finger/spi',
        options: Options(headers: {
          'User-Agent': desktopUa,
          'Referer': 'https://www.bilibili.com/',
          'Accept': 'application/json, text/plain, */*',
        }),
      );
      final data = resp.data is Map ? (resp.data as Map)['data'] : null;
      if (data is Map) {
        final b3 = data['b_3'] as String? ?? '';
        final b4 = data['b_4'] as String? ?? '';
        final parts = <String>[];
        if (b3.isNotEmpty) parts.add('buvid3=$b3');
        if (b4.isNotEmpty) parts.add('buvid4=${Uri.encodeComponent(b4)}');
        parts.add('b_nut=${DateTime.now().millisecondsSinceEpoch ~/ 1000}');
        _anonCookie = parts.join('; ');
      }
    } catch (_) {}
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
      q = BiliWbiSigner.sign(q, imgKey: _imgKey, subKey: _subKey);
    }
    final h = <String, dynamic>{...headers, ...?extraHeaders};
    return _dio.get<dynamic>(url, queryParameters: q, options: Options(headers: h));
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
    bool wbi = false,
    String baseUrl = 'https://api.bilibili.com',
  }) async {
    final response = await getRaw('$baseUrl$path', query: query, wbi: wbi);
    final data = response.data;
    Map<String, dynamic> json;
    if (data is Map) {
      json = Map<String, dynamic>.from(data);
    } else if (data is String) {
      try {
        final decoded = jsonDecode(data);
        json = Map<String, dynamic>.from(decoded as Map);
      } catch (_) {
        throw BiliApiException(response.statusCode ?? -1, 'HTTP ${response.statusCode ?? 'error'}');
      }
    } else {
      throw BiliApiException(response.statusCode ?? -1, 'Unexpected response format');
    }
    final code = (json['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      throw BiliApiException(code, json['message'] as String? ?? 'Request failed');
    }
    if ((response.statusCode ?? 200) >= 400) {
      throw BiliApiException(response.statusCode ?? -1, 'HTTP ${response.statusCode}');
    }
    return json;
  }

  Future<String> getText(String url, {Map<String, dynamic>? extraHeaders}) async {
    final response = await _dio.get<dynamic>(
      url,
      options: Options(headers: {...headers, ...?extraHeaders}, responseType: ResponseType.plain),
    );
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
    var body = <String, dynamic>{...?data};
    if (wbi) {
      await _ensureWbiKeys();
      body = BiliWbiSigner.sign(body, imgKey: _imgKey, subKey: _subKey);
    }
    await _ensureAnonCookie();
    final response = await _dio.post<dynamic>(
      '$baseUrl$path',
      data: body.map((k, v) => MapEntry(k, '$v')),
      options: Options(
        headers: headers,
        contentType: Headers.formUrlEncodedContentType,
      ),
    );
    final raw = response.data;
    Map<String, dynamic> json;
    if (raw is Map) {
      json = Map<String, dynamic>.from(raw);
    } else if (raw is String) {
      try {
        json = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {
        throw BiliApiException(response.statusCode ?? -1, 'HTTP ${response.statusCode ?? 'error'}');
      }
    } else {
      throw BiliApiException(response.statusCode ?? -1, 'Unexpected response format');
    }
    final code = (json['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      throw BiliApiException(code, json['message'] as String? ?? 'Request failed');
    }
    return json;
  }

  Future<void> _ensureWbiKeys() async {
    if (_imgKey.isNotEmpty && _subKey.isNotEmpty) return;
    final response = await _dio.get<dynamic>(
      'https://api.bilibili.com/x/web-interface/nav',
      options: Options(headers: headers),
    );
    final data = response.data;
    Map<String, dynamic> json;
    if (data is Map) {
      json = Map<String, dynamic>.from(data);
    } else {
      json = Map<String, dynamic>.from(jsonDecode('$data') as Map);
    }
    final navData = json['data'];
    if (navData is Map) {
      final wbiImg = navData['wbi_img'];
      if (wbiImg is Map) {
        _imgKey = _keyFromUrl(wbiImg['img_url'] as String? ?? '');
        _subKey = _keyFromUrl(wbiImg['sub_url'] as String? ?? '');
        session = session.copyWith(imgKey: _imgKey, subKey: _subKey);
      }
    }
    if (_imgKey.isEmpty || _subKey.isEmpty) {
      throw const BiliApiException(-1, 'Failed to fetch WBI keys');
    }
  }

  String _keyFromUrl(String url) {
    if (url.isEmpty) return '';
    final name = Uri.parse(url).pathSegments.last;
    final dot = name.indexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}
