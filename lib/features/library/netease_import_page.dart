import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/models/track.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../library/playlist_controller.dart';

class _NeteasePlaylist {
  final int id;
  final String name;
  final int count;
  const _NeteasePlaylist(this.id, this.name, this.count);
}

class _SongRef {
  final String name;
  final String artist;
  const _SongRef(this.name, this.artist);
}

/// 实验性功能：从网易云音乐导入歌单。
/// 扫码登录 → 选歌单 → 取前 N 首 → 在 B 站搜索取第一条结果 → 写入本地歌单。
/// 全程在客户端本地请求，不经过拾音服务器。
class NeteaseImportPage extends ConsumerStatefulWidget {
  const NeteaseImportPage({super.key});

  @override
  ConsumerState<NeteaseImportPage> createState() => _NeteaseImportPageState();
}

class _NeteaseImportPageState extends ConsumerState<NeteaseImportPage> {
  final Dio _api = Dio(BaseOptions(
    baseUrl: 'https://music.163.com',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    validateStatus: (_) => true,
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
      'Referer': 'https://music.163.com/',
      'Cookie': 'os=pc; appver=2.9.7',
    },
  ));

  String _status = '请点击下方按钮生成登录二维码';
  String? _qrData;
  String _cookie = '';
  bool _polling = false;
  bool _pollInFlight = false;
  bool _afterLoginStarted = false;
  int _loginGeneration = 0;
  Timer? _pollTimer;
  List<_NeteasePlaylist> _playlists = [];
  int? _selectedPlaylist;
  final TextEditingController _countCtrl = TextEditingController(text: '100');
  String? _targetPlaylistId;
  bool _importing = false;
  bool _cancelRequested = false;
  int _done = 0;
  int _total = 0;
  int _failed = 0;
  int _skipped = 0;
  int _processed = 0;
  String _progressText = '';

  @override
  void dispose() {
    _loginGeneration++;
    _polling = false;
    _pollTimer?.cancel();
    _countCtrl.dispose();
    _api.close();
    super.dispose();
  }

  // ── 登录流程 ──

  Future<void> _startLogin() async {
    final generation = ++_loginGeneration;
    _pollTimer?.cancel();
    _pollInFlight = false;
    _afterLoginStarted = false;
    setState(() {
      _polling = true;
      _status = '正在获取二维码…';
      _qrData = null;
      _playlists = [];
      _selectedPlaylist = null;
    });
    try {
      final resp = await _api.post(
        '/api/login/qrcode/unikey',
        options: Options(contentType: Headers.formUrlEncodedContentType),
        data: {'type': 1},
      );
      if (!mounted || generation != _loginGeneration) return;
      final data = resp.data;
      final key = data is Map ? data['unikey'] as String? : null;
      if (key == null || key.isEmpty) {
        setState(() {
          _polling = false;
          _status = '获取二维码失败（${resp.statusCode}）';
        });
        return;
      }
      setState(() {
        _qrData = 'https://music.163.com/login?codekey=$key';
        _status = '请用网易云音乐 App 扫码登录';
      });
      _startPolling(key, generation);
    } catch (e) {
      if (!mounted || generation != _loginGeneration) return;
      setState(() {
        _polling = false;
        _status = '网络错误：$e';
      });
    }
  }

  void _startPolling(String key, int generation) {
    _pollTimer?.cancel();
    _polling = true;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      // 上一轮请求还没回来时跳过本轮，避免慢请求与后续轮询重叠、
      // 多个 803 重复触发 _afterLogin。
      if (!mounted || !_polling || _pollInFlight) return;
      if (generation != _loginGeneration) return;
      _pollInFlight = true;
      try {
        final resp = await _api.get(
          '/api/login/qrcode/client/login',
          queryParameters: {'type': 1, 'key': key},
        );
        if (!mounted || generation != _loginGeneration || !_polling) return;
        final data = resp.data;
        if (data is! Map) return;
        final code = (data['code'] as num?)?.toInt() ?? 0;
        if (code == 800) {
          _stopPoll();
          if (mounted) setState(() => _status = '二维码已过期，请重新生成');
        } else if (code == 801) {
          if (mounted) setState(() => _status = '等待扫码…');
        } else if (code == 802) {
          // 802 = 已扫码、待用户在手机上确认，还没有登录成功，继续轮询。
          if (mounted) setState(() => _status = '已扫码，请在手机上确认登录…');
        } else if (code == 803) {
          if (_afterLoginStarted) return;
          _afterLoginStarted = true;
          _stopPoll();
          _cookie = _extractCookie(resp.headers);
          if (mounted) setState(() => _status = '登录成功，正在读取歌单…');
          await _afterLogin(generation);
        }
      } catch (_) {
      } finally {
        if (generation == _loginGeneration) _pollInFlight = false;
      }
    });
  }

  void _stopPoll() {
    _polling = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  String _extractCookie(Headers headers) {
    final raw = headers.map['set-cookie'] ?? const <String>[];
    final parts = <String>[];
    for (final c in raw) {
      final head = c.split(';').first.trim();
      if (head.startsWith('MUSIC_U=') || head.startsWith('__csrf=')) {
        parts.add(head);
      }
    }
    return parts.isEmpty ? '' : parts.join('; ');
  }

  Future<void> _afterLogin(int generation) async {
    bool isCurrent() => mounted && generation == _loginGeneration;
    try {
      final acc = await _api.get(
        '/api/nuser/account/get',
        options: Options(headers: {
          if (_cookie.isNotEmpty) 'Cookie': 'os=pc; $_cookie',
        }),
      );
      if (!isCurrent()) return;
      var uid = 0;
      final a = acc.data;
      if (a is Map) {
        final account = a['account'];
        if (account is Map) {
          uid = (account['id'] as num?)?.toInt() ?? 0;
        }
      }
      if (uid == 0) {
        if (mounted) setState(() => _status = '登录成功但读取账号失败，请重试');
        return;
      }
      final pl = await _api.get(
        '/api/user/playlist',
        queryParameters: {'uid': uid, 'limit': 1000, 'offset': 0},
        options: Options(headers: {
          if (_cookie.isNotEmpty) 'Cookie': 'os=pc; $_cookie',
        }),
      );
      if (!isCurrent()) return;
      final data = pl.data;
      final list = <_NeteasePlaylist>[];
      if (data is Map && data['playlist'] is List) {
        for (final item in data['playlist'] as List) {
          if (item is! Map) continue;
          final id = (item['id'] as num?)?.toInt();
          if (id == null) continue;
          list.add(_NeteasePlaylist(
            id,
            item['name'] as String? ?? '未命名歌单',
            (item['trackCount'] as num?)?.toInt() ?? 0,
          ));
        }
      }
      if (isCurrent()) {
        setState(() {
          _playlists = list;
              _status = list.isEmpty ? '没有读取到歌单' : '已读取 ${list.length} 个歌单，请选择要导入的歌单';
          if (list.isNotEmpty) _selectedPlaylist = list.first.id;
        });
      }
    } catch (e) {
      if (isCurrent()) setState(() => _status = '读取歌单失败：$e');
    }
  }

  // ── 歌单曲目 ──

  Future<List<_SongRef>> _fetchSongs(int playlistId, int limit) async {
    final headers = {if (_cookie.isNotEmpty) 'Cookie': 'os=pc; $_cookie'};
    try {
      final resp = await _api.get(
        '/api/playlist/track/all',
        queryParameters: {'id': playlistId, 'limit': limit, 'offset': 0},
        options: Options(headers: headers),
      );
      final data = resp.data;
      if (data is Map && data['songs'] is List) {
        final songs = _parseSongs(data['songs'] as List);
        // 空列表不直接返回：可能是接口限制/歌单类型问题，
        // 继续走下面的详情接口兜底。
        if (songs.isNotEmpty) return songs;
      }
    } catch (_) {}
    // 兜底：歌单详情
    final resp = await _api.get(
      '/api/v6/playlist/detail',
      queryParameters: {'id': playlistId, 'n': limit},
      options: Options(headers: headers),
    );
    final data = resp.data;
    final pl = data is Map ? data['playlist'] : null;
    if (pl is Map && pl['tracks'] is List) {
      return _parseSongs(pl['tracks'] as List);
    }
    return const [];
  }

  List<_SongRef> _parseSongs(List raw) {
    final out = <_SongRef>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final name = (item['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      // playlist/track/all 与 v6/playlist/detail 的歌手字段是 ar，
      // 旧接口是 artists，两个都兼容；多位歌手全部拼上，
      // 搜索关键词更准（只取第一位会丢合作歌手信息）。
      final rawArtists = item['ar'] is List ? item['ar'] : item['artists'];
      final names = <String>[];
      if (rawArtists is List) {
        for (final a in rawArtists) {
          if (a is Map) {
            final n = (a['name'] as String? ?? '').trim();
            if (n.isNotEmpty) names.add(n);
          }
        }
      }
      out.add(_SongRef(name, names.join(' / ')));
    }
    return out;
  }

  Future<void> _startImport() async {
    final playlistId = _selectedPlaylist;
    if (playlistId == null || _importing) return;
    final plMeta = _playlists.where((p) => p.id == playlistId).firstOrNull;
    final limit = (int.tryParse(_countCtrl.text.trim()) ?? 100).clamp(1, 1000);
    setState(() {
      _importing = true;
      _cancelRequested = false;
      _done = 0;
      _failed = 0;
      _skipped = 0;
      _processed = 0;
      _total = 0;
      _progressText = '正在读取歌单曲目…';
    });
    // await 前先把 notifier/source 存到局部变量，页面销毁后不再用 ref。
    final plCtrl = ref.read(playlistControllerProvider.notifier);
    final source = ref.read(primarySourceProvider);
    try {
      final songs = await _fetchSongs(playlistId, limit);
      if (!mounted) return;
      if (songs.isEmpty) {
        setState(() {
          _status = '这个歌单没有读取到歌曲（可能需要在网易云里设为公开）';
          _importing = false;
        });
        return;
      }
      final take = songs.take(limit).toList();
      String targetId = _targetPlaylistId ?? '';
      final existing =
          ref.read(playlistControllerProvider).where((p) => p.id == targetId);
      if (existing.isEmpty) {
        final created = await plCtrl.create('网易云·${plMeta?.name ?? '导入歌单'}');
        if (!mounted) return;
        targetId = created.id;
      }
      setState(() {
        _total = take.length;
        _progressText = '开始导入 0 / ${take.length}';
      });
      // 搜到的曲目先攒批再落盘：逐首 addTrack 会把全部歌单 JSON
      // 反复编码写入 SharedPreferences，导入几百首是 O(n²) 写放大。
      // 每 20 首刷一批，取消/离开页面时也把已搜到的刷进去不丢。
      final pending = <Track>[];
      Future<void> flushPending() async {
        if (pending.isEmpty) return;
        final batch = [...pending];
        pending.clear();
        final result = await plCtrl.addTracks(targetId, batch);
        _done += result.added;
        _skipped += result.skipped;
      }

      for (var i = 0; i < take.length; i++) {
        if (_cancelRequested) break;
        final song = take[i];
        try {
          final query = song.artist.isEmpty
              ? song.name
              : '${song.name} ${song.artist}';
          final results = await source.search(query);
          if (results.isNotEmpty) {
            pending.add(results.first);
            if (pending.length >= 20) await flushPending();
          } else {
            _failed++;
          }
        } catch (_) {
          _failed++;
        }
        _processed = i + 1;
        if (mounted) {
          setState(() {
            _progressText =
                '正在导入 $_processed / ${take.length} · 新增 $_done · 跳过 $_skipped · 失败 $_failed';
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 320));
        if (!mounted) {
          await flushPending();
          return;
        }
      }
      await flushPending();
      if (mounted) {
        setState(() {
          _status = _cancelRequested
              ? '已取消：新增 $_done 首，跳过 $_skipped 首，失败 $_failed 首'
              : '导入完成：新增 $_done 首，跳过 $_skipped 首，失败 $_failed 首';
          _progressText = '';
          _importing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = '导入失败：$e';
          _importing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final localPlaylists = ref.watch(playlistControllerProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Row(
                    children: [
                      Glass(
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        onTap: _importing ? null : () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Center(
                          child: Text('从网易云导入', style: Theme.of(context).textTheme.titleLarge),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                    children: [
                      Glass(
                        borderRadius: 26,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_status, style: const TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 12),
                            if (_qrData != null)
                              Center(
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: QrImageView(
                                    data: _qrData!,
                                    size: 200,
                                    backgroundColor: Colors.white,
                                  ),
                                ),
                              ),
                            if (_qrData != null) const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: _polling ? null : _startLogin,
                                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                                  label: Text(_qrData == null ? '生成登录二维码' : '重新生成二维码'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_playlists.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Glass(
                          borderRadius: 26,
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('选择歌单', style: TextStyle(fontWeight: FontWeight.w800)),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<int>(
                                // initialValue 不随外部状态更新：key 变化时
                                // 重建表单域，显示与实际选中歌单保持一致。
                                key: ValueKey('netease-source-$_selectedPlaylist'),
                                initialValue: _selectedPlaylist,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                ),
                                items: [
                                  for (final p in _playlists)
                                    DropdownMenuItem(
                                      value: p.id,
                                      child: Text('${p.name}（${p.count} 首）', overflow: TextOverflow.ellipsis),
                                    ),
                                ],
                                onChanged: _importing
                                    ? null
                                    : (v) {
                                        setState(() {
                                          _selectedPlaylist = v;
                                          _targetPlaylistId = null;
                                        });
                                      },
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text('导入数量（取前 N 首，最多 1000）',
                                        style: TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  SizedBox(
                                    width: 88,
                                    child: TextField(
                                      controller: _countCtrl,
                                      enabled: !_importing,
                                      keyboardType: TextInputType.number,
                                      textAlign: TextAlign.center,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              const Text('导入到本地歌单', style: TextStyle(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                // 切换源歌单会把 _targetPlaylistId 置 null，
                                // key 随之变化重建，显示回到「新建歌单」。
                                key: ValueKey(
                                    'netease-target-$_selectedPlaylist-${_targetPlaylistId ?? ''}'),
                                initialValue: _targetPlaylistId ?? '',
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: '',
                                    child: Text('＋ 新建歌单：网易云·${_playlists.where((p) => p.id == _selectedPlaylist).map((p) => p.name).firstOrNull ?? '导入'}',
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                  for (final p in localPlaylists)
                                    DropdownMenuItem(
                                      value: p.id,
                                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                                    ),
                                ],
                                onChanged: _importing
                                    ? null
                                    : (v) => setState(() => _targetPlaylistId = v),
                              ),
                              const SizedBox(height: 16),
                              if (_importing) ...[
                                LinearProgressIndicator(
                                  value: _total > 0 ? _processed / _total : null,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                const SizedBox(height: 8),
                                Text(_progressText,
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        )),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: OutlinedButton.icon(
                                    onPressed: () => setState(() => _cancelRequested = true),
                                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                                    label: const Text('停止导入'),
                                  ),
                                ),
                              ] else
                                FilledButton.icon(
                                  onPressed: _selectedPlaylist == null ? null : _startImport,
                                  icon: const Icon(Icons.playlist_add_rounded, size: 18),
                                  label: const Text('开始导入'),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        '说明：每一首歌会在 B 站按「歌名 歌手」搜索并取第一个搜索结果；网易云客户端接口可能有频率限制，导入完成后请检查歌单。歌单为空时通常是该歌单不公开。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
