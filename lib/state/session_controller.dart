import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../source/bilibili/bili_client.dart';
import '../source/bilibili/bili_session.dart';

class SessionController extends StateNotifier<BiliSession> {
  SessionController(this._client) : super(BiliSession.empty);

  final BiliClient _client;
  static const _prefsKey = 'bili_session_v1';

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return;
    final session = BiliSession.decode(raw);
    _client.setSession(session);
    if (mounted) state = session;
  }

  Future<void> save(BiliSession session) async {
    _client.setSession(session);
    state = session;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, session.encode());
  }

  Future<void> logout() async {
    const empty = BiliSession.empty;
    _client.setSession(empty);
    state = empty;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }
}
