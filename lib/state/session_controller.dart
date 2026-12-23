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

  Future<void> restore() async {
    try {
      var raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) {
        // 旧版本明文存在 SharedPreferences，迁移到安全存储后删除明文
        final prefs = await SharedPreferences.getInstance();
        final legacy = prefs.getString(_legacyPrefsKey);
        if (legacy != null && legacy.isNotEmpty) {
          raw = legacy;
          await _storage.write(key: _key, value: legacy);
          await prefs.remove(_legacyPrefsKey);
        }
      }
      if (raw == null || raw.isEmpty) return;
      final session = BiliSession.decode(raw);
      _client.setSession(session);
      if (mounted) state = session;
    } catch (_) {}
  }

  Future<void> save(BiliSession session) async {
    _client.setSession(session);
    state = session;
    try {
      await _storage.write(key: _key, value: session.encode());
    } catch (_) {}
  }

  Future<void> logout() async {
    const empty = BiliSession.empty;
    _client.setSession(empty);
    state = empty;
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }
}
