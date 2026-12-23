import 'dart:convert';
import 'package:dio/dio.dart';
import 'bili_client.dart';
import 'bili_session.dart';

class BiliQrCode {
  final String url;
  final String key;
  const BiliQrCode({required this.url, required this.key});
}

class BiliQrPollResult {
  final int code;
  final String message;
  final BiliSession? session;
  const BiliQrPollResult({required this.code, required this.message, this.session});
}

class BiliAuth {
  BiliAuth(this.client);
  final BiliClient client;

  static const _passport = 'https://passport.bilibili.com';

  Future<BiliQrCode> generateQrCode() async {
    final json = await client.getJson(
      '/x/passport-login/web/qrcode/generate',
      baseUrl: _passport,
    );
    final data = Map<String, dynamic>.from(json['data'] as Map);
    return BiliQrCode(
      url: data['url'] as String? ?? '',
      key: data['qrcode_key'] as String? ?? '',
    );
  }

  Future<BiliQrPollResult> pollQrCode(String key) async {
    final response = await client.getRaw(
      '$_passport/x/passport-login/web/qrcode/poll',
      query: {'qrcode_key': key},
    );
    final raw = response.data;
    final json = raw is Map
        ? Map<String, dynamic>.from(raw)
        : Map<String, dynamic>.from(jsonDecode('$raw') as Map);
    if (((json['code'] as num?)?.toInt() ?? -1) != 0) {
      return BiliQrPollResult(
        code: (json['code'] as num?)?.toInt() ?? -1,
        message: json['message'] as String? ?? 'Request failed',
      );
    }
    final data = Map<String, dynamic>.from((json['data'] as Map?) ?? {});
    final code = (data['code'] as num?)?.toInt() ?? -1;
    final message = data['message'] as String? ?? '';
    if (code != 0) {
      return BiliQrPollResult(code: code, message: message);
    }
    final cookies = _extractCookies(response.headers);
    final sessData = cookies['SESSDATA'] ?? '';
    final biliJct = cookies['bili_jct'] ?? '';
    final dedeUserId = cookies['DedeUserID'] ?? '';
    if (sessData.isEmpty || biliJct.isEmpty || dedeUserId.isEmpty) {
      return const BiliQrPollResult(code: -1, message: '登录成功但未拿到 Cookie，请重试');
    }
    final session = BiliSession(
      sessData: sessData,
      biliJct: biliJct,
      dedeUserId: dedeUserId,
      refreshToken: data['refresh_token'] as String? ?? '',
      cookie: cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
    );
    return BiliQrPollResult(code: 0, message: message, session: session);
  }

  Map<String, String> _extractCookies(Headers headers) {
    final result = <String, String>{};
    final setCookies = headers.map['set-cookie'] ?? const <String>[];
    for (final header in setCookies) {
      final first = header.split(';').first;
      final idx = first.indexOf('=');
      if (idx > 0) {
        result[first.substring(0, idx).trim()] = first.substring(idx + 1).trim();
      }
    }
    return result;
  }
}
