import 'dart:convert';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AI 错误分类，供 UI 按类型给不同提示（如 Mood DJ 兜底时说明原因），
/// 而不是把所有失败都吞成同一种文案。
enum AiErrorKind {
  /// 配额/点数不足或请求过于频繁（429/402）。
  quota,

  /// 连不上服务或响应超时。
  network,

  /// AI 返回内容为空或无法解析。
  parse,

  /// 本地密钥失效（401）或尚未注册。
  auth,

  /// 其他服务端错误。
  unknown,
}

class AiException implements Exception {
  final String message;
  final AiErrorKind kind;
  const AiException(this.message, {this.kind = AiErrorKind.unknown});

  @override
  String toString() => message;
}

/// 按字符（rune）截断，避免 substring 把 emoji 等代理对切成乱码。
String aiTruncate(String text, int maxChars) {
  if (maxChars <= 0) return '';
  final runes = text.runes;
  if (runes.length <= maxChars) return text;
  return '${String.fromCharCodes(runes.take(maxChars))}…';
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
  Future<void>? _restoreFuture;
  bool _keyInvalid = false;

  bool get hasKey => _key != null && _key!.isNotEmpty;

  /// 本地密钥已被服务端拒绝（401）。失效密钥会被清除，
  /// UI 据此展示「重新注册」入口，而不是误以为仍已注册。
  bool get keyInvalid => _keyInvalid;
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

  /// 并发调用共享同一个 Future，避免第二个调用在密钥还没读出来时
  /// 就误判「未注册」。读取失败不向上抛（启动时是 fire-and-forget），
  /// 但会清掉缓存，下一次调用可以重试。
  Future<void> restore() async {
    final future = _restoreFuture ??= _doRestore();
    try {
      await future;
    } catch (_) {
      if (identical(_restoreFuture, future)) _restoreFuture = null;
    }
  }

  Future<void> _doRestore() async {
    Object? firstError;
    try {
      _key = await _storage.read(key: _keyStorageKey);
    } catch (e) {
      firstError = e;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      _termsVersion = prefs.getString(_versionPrefKey);
      _acceptedAt = prefs.getString(_acceptedAtPrefKey);
    } catch (e) {
      firstError ??= e;
    }
    if (firstError != null) throw firstError;
  }

  bool isReadyFor(String version) =>
      hasKey && !_keyInvalid && _termsVersion == version;

  /// 401 时清除失效密钥（保留条款版本记录），让重新注册流程能走通。
  Future<void> _handleKeyInvalid() async {
    _keyInvalid = true;
    _key = null;
    _lastQuota = null;
    try {
      await _storage.delete(key: _keyStorageKey);
    } catch (_) {}
  }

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
    final acceptedAt = DateTime.now().toIso8601String();
    final oldKey = _key;
    final oldVersion = _termsVersion;
    final oldAcceptedAt = _acceptedAt;
    // 先落盘再改内存状态；任一步失败都回滚，不假装注册成功，
    // 避免「当次可用、重启后密钥丢失」的状态不一致。
    var keyWritten = false;
    try {
      await _storage.write(key: _keyStorageKey, value: newKey);
      keyWritten = true;
      final prefs = await SharedPreferences.getInstance();
      final versionOk = await prefs.setString(_versionPrefKey, terms.version);
      final acceptedOk =
          await prefs.setString(_acceptedAtPrefKey, acceptedAt);
      if (!versionOk || !acceptedOk) {
        throw StateError('写入使用要求版本记录失败');
      }
    } catch (_) {
      if (keyWritten) {
        // 密钥已写入但版本记录失败：尽量恢复旧密钥，没有旧密钥则删除新密钥。
        try {
          if (oldKey != null && oldKey.isNotEmpty) {
            await _storage.write(key: _keyStorageKey, value: oldKey);
          } else {
            await _storage.delete(key: _keyStorageKey);
          }
        } catch (_) {}
      }
      _key = oldKey;
      _termsVersion = oldVersion;
      _acceptedAt = oldAcceptedAt;
      throw const AiException('注册成功但保存密钥失败，请重试');
    }
    _key = newKey;
    _termsVersion = terms.version;
    _acceptedAt = acceptedAt;
    _keyInvalid = false;
  }

  Future<void> clearLocalRegistration() async {
    _key = null;
    _termsVersion = null;
    _acceptedAt = null;
    _keyInvalid = false;
    _lastQuota = null;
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
    if (!hasKey) {
      throw AiException(
        _keyInvalid ? '本地密钥已失效，请重新阅读使用要求并注册密钥' : '尚未注册 AI 服务密钥',
        kind: AiErrorKind.auth,
      );
    }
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
            // 最后一道防线：无论调用方拼了什么字段，prompt 长度都有上限，
            // 避免超长歌名/描述把请求撑爆或白耗配额。各调用方另有字段级截断。
            {'role': 'system', 'content': aiTruncate(systemPrompt, 4000)},
            {'role': 'user', 'content': aiTruncate(userPrompt, 6000)},
          ],
        },
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout) {
        throw const AiException('AI 服务响应超时，请稍后再试',
            kind: AiErrorKind.network);
      }
      throw const AiException('AI 服务请求失败，请检查网络',
          kind: AiErrorKind.network);
    } catch (_) {
      throw const AiException('AI 服务请求失败', kind: AiErrorKind.network);
    }
    if (resp.statusCode == 401) {
      await _handleKeyInvalid();
      throw const AiException('本地密钥已失效并已清除，请重新阅读使用要求并注册密钥',
          kind: AiErrorKind.auth);
    }
    if (resp.statusCode == 429 || resp.statusCode == 402) {
      throw AiException(_messageOf(resp, '请求过于频繁，请稍后再试'),
          kind: AiErrorKind.quota);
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
      throw const AiException('AI 没有返回内容，请重试', kind: AiErrorKind.parse);
    }
    _refreshQuotaSilently();
    return content.trim();
  }

  Future<AiQuota> fetchQuota() async {
    await restore();
    if (!hasKey) {
      throw AiException(
        _keyInvalid ? '本地密钥已失效，请重新阅读使用要求并注册密钥' : '尚未注册 AI 服务密钥',
        kind: AiErrorKind.auth,
      );
    }
    Response<dynamic> resp;
    try {
      resp = await _dio.get(
        '/v1/ai/quota',
        options: Options(headers: {'Authorization': 'Bearer $key'}),
      );
    } catch (_) {
      throw const AiException('无法获取今日 AI 点数', kind: AiErrorKind.network);
    }
    if (resp.statusCode == 401) {
      await _handleKeyInvalid();
      throw const AiException('本地密钥已失效并已清除，请重新阅读使用要求并注册密钥',
          kind: AiErrorKind.auth);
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
