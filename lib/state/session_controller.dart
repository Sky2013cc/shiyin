import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../source/bilibili/bili_client.dart';
import '../source/bilibili/bili_session.dart';

class SessionController extends StateNotifier<BiliSession> {
  SessionController(this._client) : super(BiliSession.empty);

  final BiliClient _client;
  static const _key = 'bili_session_v1';
  static const _legacyPrefsKey = 'bili_session_v1';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<bool>? _restoreFuture;
  int _version = 0;
  String? _lastPersistenceError;

  /// 最近一次持久化失败的说明（save/logout 返回 false 时有值）。
  String? get lastPersistenceError => _lastPersistenceError;

  /// 并发调用共享同一个 Future；失败不向上抛（启动时是
  /// fire-and-forget），但清掉缓存以便下次重试。
  /// 迁移未彻底完成（明文没删掉等）时同样允许下次重试清理。
  Future<void> restore() async {
    final future = _restoreFuture ??= _doRestore();
    var retryable = false;
    try {
      retryable = await future;
    } catch (_) {
      retryable = true;
    }
    if (retryable && identical(_restoreFuture, future)) {
      _restoreFuture = null;
    }
  }

  /// 返回 true 表示下次 restore() 应重试（读取失败或迁移未完成）。
  Future<bool> _doRestore() async {
    final versionAtStart = _version;
    var retryable = false;

    String? raw;
    try {
      raw = await _storage.read(key: _key);
    } catch (_) {
      retryable = true;
    }

    String? legacy;
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      legacy = prefs.getString(_legacyPrefsKey);
    } catch (_) {
      retryable = true;
    }

    BiliSession? session = _tryDecode(raw);
    if (raw != null && raw.isNotEmpty && session == null) {
      // 安全存储里是损坏数据：清掉，避免每次启动静默失败。
      try {
        await _storage.delete(key: _key);
      } catch (_) {
        retryable = true;
      }
    }

    if (session != null) {
      // 已有安全存储会话；旧明文若还在，顺手清掉。
      if (legacy != null && legacy.isNotEmpty) {
        try {
          await prefs?.remove(_legacyPrefsKey);
        } catch (_) {
          retryable = true;
        }
      }
    } else if (legacy != null && legacy.isNotEmpty) {
      final legacySession = _tryDecode(legacy);
      if (legacySession == null) {
        // 明文也是损坏数据：清掉，不再反复尝试。
        try {
          await prefs?.remove(_legacyPrefsKey);
        } catch (_) {
          retryable = true;
        }
      } else {
        // 先用 legacy 值登录，迁移失败也不影响本次使用，
        // 明文保留到下次 restore 重试清理。
        session = legacySession;
        try {
          await _storage.write(key: _key, value: legacy);
          try {
            await prefs?.remove(_legacyPrefsKey);
          } catch (_) {
            retryable = true;
          }
        } catch (_) {
          retryable = true;
        }
      }
    }

    if (session == null) return retryable;
    // restore 期间用户已登录/退出时，旧结果不得覆盖新状态。
    if (versionAtStart != _version) return retryable;
    _client.setSession(session);
    if (mounted) state = session;
    return retryable;
  }

  BiliSession? _tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final json = Map<String, dynamic>.from(decoded);
      for (final field in const [
        'sessData',
        'biliJct',
        'dedeUserId',
        'refreshToken',
        'cookie',
        'imgKey',
        'subKey',
      ]) {
        final value = json[field];
        if (value != null && value is! String) return null;
      }
      final session = BiliSession.fromJson(json);
      return session.isLoggedIn ? session : null;
    } catch (_) {
      return null;
    }
  }

  /// 保存会话。返回 false 表示持久化失败（本次运行仍是登录状态，
  /// 但重启后可能丢失），调用方应提示用户；旧调用方忽略返回值也不受影响。
  Future<bool> save(BiliSession session) async {
    _version++;
    _client.setSession(session);
    if (mounted) state = session;
    try {
      await _storage.write(key: _key, value: session.encode());
      _lastPersistenceError = null;
      return true;
    } catch (e) {
      _lastPersistenceError = '保存登录状态失败：$e';
      return false;
    }
  }

  /// 退出登录。返回 false 表示本地凭据没删干净，重启后可能恢复登录，
  /// 调用方应提示用户；旧调用方忽略返回值也不受影响。
  Future<bool> logout() async {
    _version++;
    const empty = BiliSession.empty;
    _client.setSession(empty);
    if (mounted) state = empty;
    var ok = true;
    try {
      await _storage.delete(key: _key);
    } catch (e) {
      ok = false;
      _lastPersistenceError = '清除登录状态失败：$e';
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyPrefsKey);
    } catch (e) {
      ok = false;
      _lastPersistenceError = '清除旧登录状态失败：$e';
    }
    if (ok) _lastPersistenceError = null;
    return ok;
  }
}
