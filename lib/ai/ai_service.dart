import 'dart:convert';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AiException implements Exception {
  final String message;
  const AiException(this.message);

  @override
  String toString() => message;
}

class AiTermsSection {
  final String title;
  final List<String> items;

  const AiTermsSection({required this.title, required this.items});

  factory AiTermsSection.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return AiTermsSection(
      title: json['title'] as String? ?? '',
      items: rawItems is List
          ? rawItems.whereType<Object>().map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class AiTerms {
  final String version;
  final String updatedAt;
  final String title;
  final String intro;
  final List<AiTermsSection> sections;
  final String agreement;

  const AiTerms({
    required this.version,
    required this.updatedAt,
    required this.title,
    required this.intro,
    required this.sections,
    required this.agreement,
  });

  factory AiTerms.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'];
    return AiTerms(
      version: json['version'] as String? ?? '',
      updatedAt: json['updatedAt'] as String? ?? '',
      title: json['title'] as String? ?? 'AI 服务使用要求',
      intro: json['intro'] as String? ?? '',
      sections: rawSections is List
          ? rawSections
              .whereType<Map>()
              .map((e) => AiTermsSection.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      agreement: json['agreement'] as String? ?? '',
    );
  }
}

class AiQuota {
  final bool unlimited;
  final double limit;
  final double used;
  final double remaining;
  final String? resetAt;
  final double inputPerMillion;
  final double outputPerMillion;
  final double cachedPerMillion;

  const AiQuota({
    this.unlimited = false,
    this.limit = 0,
    this.used = 0,
    this.remaining = 0,
    this.resetAt,
    this.inputPerMillion = 20,
    this.outputPerMillion = 80,
    this.cachedPerMillion = 2,
  });

  factory AiQuota.fromJson(Map<String, dynamic> json) {
    final pricing = json['pricing'];
    double numOf(dynamic v, double fallback) => v is num ? v.toDouble() : fallback;
    return AiQuota(
      unlimited: json['unlimited'] == true,
      limit: numOf(json['limit'], 0),
      used: numOf(json['used'], 0),
      remaining: numOf(json['remaining'], 0),
      resetAt: json['resetAt'] as String?,
      inputPerMillion: pricing is Map ? numOf(pricing['inputPerMillion'], 20) : 20,
      outputPerMillion: pricing is Map ? numOf(pricing['outputPerMillion'], 80) : 80,
      cachedPerMillion: pricing is Map ? numOf(pricing['cachedPerMillion'], 2) : 2,
    );
  }
}

/// 统一 AI 网关：任何 AI 功能都必须先阅读使用要求、向服务器注册密钥，
/// 密钥只保存在本机安全存储（flutter_secure_storage）中。
class AiService {
  AiService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 90),
              sendTimeout: const Duration(seconds: 30),
              validateStatus: (_) => true,
              headers: {
                // 服务端只接受拾音官方客户端（严格 UA + 特定请求头）
                'User-Agent': _clientUserAgent,
                'X-Shiyin-Client': kShiyinClientHeader,
              },
            ));

  final Dio _dio;

  static const String baseUrl = 'https://notrack.yuzucloud.xyz';
  static const String kShiyinClientHeader = 'shiyin-music/1';
  static String get _clientUserAgent {
    final os = Platform.isAndroid
        ? 'Android'
        : Platform.isWindows
            ? 'Windows'
            : Platform.isIOS
                ? 'iOS'
                : 'Desktop';
    return 'Shiyin/0.9.0 ($os; app.shiyin.music)';
  }
  static const String model = 'notrack-c';
  static const String clientId = 'shiyin';

  static const String _keyStorageKey = 'ai_notrack_key_v1';
  static const String _versionPrefKey = 'ai_terms_version_v1';
  static const String _acceptedAtPrefKey = 'ai_terms_accepted_at_v1';
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  String? _key;
  String? _termsVersion;
  String? _acceptedAt;
  AiQuota? _lastQuota;
  bool _restored = false;

  bool get hasKey => _key != null && _key!.isNotEmpty;
  AiQuota? get lastQuota => _lastQuota;
  String get key => _key ?? '';
  String? get termsVersion => _termsVersion;
  String? get acceptedAt => _acceptedAt;

  String get maskedKey {
    final k = _key;
    if (k == null || k.isEmpty) return '未注册';
    if (k.length <= 12) return '••••••';
    return '${k.substring(0, 6)}…${k.substring(k.length - 4)}';
  }

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      _key = await _storage.read(key: _keyStorageKey);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      _termsVersion = prefs.getString(_versionPrefKey);
      _acceptedAt = prefs.getString(_acceptedAtPrefKey);
    } catch (_) {}
  }

  bool isReadyFor(String version) => hasKey && _termsVersion == version;

  Future<AiTerms> fetchTerms() async {
    Response<dynamic> resp;
    try {
      resp = await _dio.get('/v1/ai/usage-terms');
    } catch (_) {
      throw const AiException('无法连接 AI 服务，请检查网络后重试');
    }
    if (resp.statusCode != 200) {
      throw AiException(_messageOf(resp, '获取使用要求失败（${resp.statusCode}）'));
    }
    final data = resp.data;
    final terms = data is Map ? data['terms'] : null;
    if (terms is! Map) throw const AiException('使用要求格式异常');
    return AiTerms.fromJson(Map<String, dynamic>.from(terms));
  }

  Future<void> acceptTerms(AiTerms terms) async {
    await restore();
    Response<dynamic> resp;
    try {
      resp = await _dio.post('/v1/ai/keys/register', data: {
        'accepted': true,
        'termsVersion': terms.version,
        'client': clientId,
        'platform': _platformName(),
      });
    } catch (_) {
      throw const AiException('注册密钥失败：无法连接服务器');
    }
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw AiException(_messageOf(resp, '注册密钥失败（${resp.statusCode}）'));
    }
    final data = resp.data;
    final newKey = data is Map ? data['key'] : null;
    if (newKey is! String || newKey.isEmpty) {
      throw const AiException('服务器没有返回有效密钥');
    }
    _key = newKey;
    _termsVersion = terms.version;
    _acceptedAt = DateTime.now().toIso8601String();
    try {
      await _storage.write(key: _keyStorageKey, value: newKey);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_versionPrefKey, terms.version);
      await prefs.setString(_acceptedAtPrefKey, _acceptedAt!);
    } catch (_) {}
  }

  Future<void> clearLocalRegistration() async {
    _key = null;
    _termsVersion = null;
    _acceptedAt = null;
    try {
      await _storage.delete(key: _keyStorageKey);
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_versionPrefKey);
      await prefs.remove(_acceptedAtPrefKey);
    } catch (_) {}
  }

  Future<String> chat({
    required String systemPrompt,
    required String userPrompt,
    double temperature = 0.6,
  }) async {
    await restore();
    if (!hasKey) throw const AiException('尚未注册 AI 服务密钥');
    Response<dynamic> resp;
    try {
      resp = await _dio.post(
        '/v1/chat/completions',
        options: Options(headers: {'Authorization': 'Bearer $key'}),
        data: {
          'model': model,
          'stream': false,
          'temperature': temperature,
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {'role': 'user', 'content': userPrompt},
          ],
        },
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw const AiException('AI 服务响应超时，请稍后再试');
      }
      throw const AiException('AI 服务请求失败，请检查网络');
    } catch (_) {
      throw const AiException('AI 服务请求失败');
    }
    if (resp.statusCode == 401) {
      throw const AiException('本地密钥已失效，请在设置中重新阅读使用要求并注册');
    }
    if (resp.statusCode == 429) {
      throw AiException(_messageOf(resp, '请求过于频繁，请稍后再试'));
    }
    if (resp.statusCode != 200) {
      throw AiException(_messageOf(resp, 'AI 服务返回错误（${resp.statusCode}）'));
    }
    final data = resp.data;
    String? content;
    if (data is Map) {
      final choices = data['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map) {
          final message = first['message'];
          if (message is Map) content = message['content'] as String?;
        }
      }
    }
    if (content == null || content.trim().isEmpty) {
      throw const AiException('AI 没有返回内容，请重试');
    }
    _refreshQuotaSilently();
    return content.trim();
  }

  Future<AiQuota> fetchQuota() async {
    await restore();
    if (!hasKey) throw const AiException('尚未注册 AI 服务密钥');
    Response<dynamic> resp;
    try {
      resp = await _dio.get(
        '/v1/ai/quota',
        options: Options(headers: {'Authorization': 'Bearer $key'}),
      );
    } catch (_) {
      throw const AiException('无法获取今日 AI 点数');
    }
    if (resp.statusCode != 200) {
      throw AiException(_messageOf(resp, '获取今日 AI 点数失败（${resp.statusCode}）'));
    }
    final data = resp.data;
    if (data is! Map) throw const AiException('AI 点数格式异常');
    final quota = AiQuota.fromJson(Map<String, dynamic>.from(data));
    _lastQuota = quota;
    return quota;
  }

  void _refreshQuotaSilently() {
    fetchQuota().catchError((_) => _lastQuota ?? const AiQuota());
  }

  String _messageOf(Response<dynamic> resp, String fallback) {
    final data = resp.data;
    if (data is Map) {
      final err = data['error'];
      if (err is Map) {
        final msg = err['message'];
        if (msg is String && msg.isNotEmpty) return msg;
      }
      final m = data['message'];
      if (m is String && m.isNotEmpty) return m;
    }
    return fallback;
  }

  /// 从模型回复中提取 JSON 对象（兼容 markdown 代码块与前后说明文字）。
  static String extractJson(String text) {
    var s = text.trim();
    s = s.replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '');
    s = s.replaceAll(RegExp(r'```\s*$'), '').trim();
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start >= 0 && end > start) s = s.substring(start, end + 1);
    return s;
  }

  static String _platformName() {
    try {
      if (Platform.isAndroid) return 'android';
      if (Platform.isIOS) return 'ios';
      if (Platform.isWindows) return 'windows';
      if (Platform.isMacOS) return 'macos';
      if (Platform.isLinux) return 'linux';
    } catch (_) {}
    return 'other';
  }
}

Map<String, dynamic> aiDecodeObject(String text) {
  final decoded = jsonDecode(AiService.extractJson(text));
  if (decoded is Map) return Map<String, dynamic>.from(decoded);
  throw const FormatException('AI 返回的不是 JSON 对象');
}
