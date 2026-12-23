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
    if (session.cookie.isNotEmpty) map['Cookie'] = session.cookie;
    return map;
  }

  Future<Response<dynamic>> getRaw(
    String url, {
    Map<String, dynamic>? query,
    bool wbi = false,
    Map<String, dynamic>? extraHeaders,
  }) async {
    var q = <String, dynamic>{...?query};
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
      final decoded = jsonDecode(data);
      json = Map<String, dynamic>.from(decoded as Map);
    } else {
      throw const BiliApiException(-1, 'Unexpected response format');
    }
    final code = (json['code'] as num?)?.toInt() ?? -1;
    if (code != 0) {
      throw BiliApiException(code, json['message'] as String? ?? 'Request failed');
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
