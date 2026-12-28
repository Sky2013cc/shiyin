import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_session/audio_session.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/models/stream_info.dart';
import '../core/models/track.dart';
import '../core/source/source_api.dart';
import '../features/effects/effects_controller.dart';
import 'audio_handler.dart';
import 'playback_settings.dart';
import 'providers.dart';
import '../features/downloads/download_controller.dart' show DownloadStatus;

enum LoopMode { none, all, one }

class PlayerState {
  final List<Track> queue;
  final int index;
  final bool playing;
  final bool loading;
  final Duration position;
  final Duration duration;
  final LoopMode repeatMode;
  final bool shuffle;
  final String? error;
  final String qualityLabel;
  final double speed;
  final DateTime? sleepAt;

  const PlayerState({
    this.queue = const [],
    this.index = -1,
    this.playing = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.repeatMode = LoopMode.none,
    this.shuffle = false,
    this.error,
    this.qualityLabel = '',
    this.speed = 1.0,
    this.sleepAt,
  });

  Track? get currentTrack {
    if (index < 0 || index >= queue.length) return null;
    return queue[index];
  }

  PlayerState copyWith({
    List<Track>? queue,
    int? index,
    bool? playing,
    bool? loading,
    Duration? position,
    Duration? duration,
    LoopMode? repeatMode,
    bool? shuffle,
    String? error,
    bool clearError = false,
    String? qualityLabel,
    double? speed,
    DateTime? sleepAt,
    bool clearSleep = false,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      index: index ?? this.index,
      playing: playing ?? this.playing,
      loading: loading ?? this.loading,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      repeatMode: repeatMode ?? this.repeatMode,
      shuffle: shuffle ?? this.shuffle,
      error: clearError ? null : (error ?? this.error),
      qualityLabel: qualityLabel ?? this.qualityLabel,
      speed: speed ?? this.speed,
      sleepAt: clearSleep ? null : (sleepAt ?? this.sleepAt),
    );
  }
}

class PlayerController extends StateNotifier<PlayerState>
    implements PlayerCommandTarget {
  PlayerController(this._source, {this.onTrackPlayed}) : super(const PlayerState()) {
    _player = Player();
    // 所有订阅统一保存，dispose 时全部取消，避免销毁后回调读写已释放的 state。
    _subscriptions.add(_player.stream.playing.listen((playing) {
      if (!mounted) return;
      state = state.copyWith(playing: playing);
      _syncHandler();
    }));
    _subscriptions.add(_player.stream.position.listen((position) {
      if (!mounted) return;
      state = state.copyWith(position: position);
      // position 高频更新：通知栏同步节流到约 1 秒一次，系统会按 speed 外推进度。
      _syncHandlerThrottled();
    }));
    _subscriptions.add(_player.stream.duration.listen((duration) {
      if (!mounted) return;
      state = state.copyWith(duration: duration);
      _syncHandler();
    }));
    _subscriptions.add(_player.stream.buffer.listen((buffer) {
      if (!mounted) return;
      _buffered = buffer;
      _syncHandlerThrottled();
    }));
    _subscriptions.add(_player.stream.completed.listen((done) {
      if (done && mounted) _onCompleted();
    }));
    _subscriptions.add(_player.stream.error.listen(_handleStreamError));
    try {
      PlayerAudioService.handler.attachTarget(this);
    } catch (_) {}
    _applyEffect(AfFilterBus.current);
    _initAudioSession();
  }

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      if (!mounted) return;
      _subscriptions.add(session.interruptionEventStream.listen((event) {
        if (!mounted) return;
        if (event.begin) {
          _manualPauseDuringInterruption = false;
          // 只在确实因中断而暂停时才记恢复标记：设置关闭或本来就暂停时，
          // 中断结束不得自己响起来。
          if (state.playing && PlaybackPrefs.externalAudioFocus) {
            _resumeAfterInterruption = true;
            _pausingForInterruption = true;
            pause().whenComplete(() => _pausingForInterruption = false);
          } else {
            _resumeAfterInterruption = false;
          }
        } else {
          // audio_session 的 AudioInterruptionEvent 没有 shouldResume，
          // 靠恢复标记 + 手动暂停标记判断是否自动恢复。
          final shouldResume = _resumeAfterInterruption &&
              !_manualPauseDuringInterruption &&
              PlaybackPrefs.externalAudioFocus;
          _resumeAfterInterruption = false;
          _manualPauseDuringInterruption = false;
          if (shouldResume) play();
        }
      }));
      // 拔出耳机 / 断开蓝牙：按设置自动暂停
      _subscriptions.add(session.becomingNoisyEventStream.listen((_) {
        if (!mounted) return;
        if (state.playing && PlaybackPrefs.externalAutoPause) pause();
      }));
    } catch (_) {}
  }

  Future<void> _handleStreamError(String message) async {
    if (!mounted || message.isEmpty) return;
    // 同一时间只处理一个错误恢复：备用 URL 打开期间再来的 error 事件
    // 不得并发推进 _backupIndex、重复打开。
    if (_errorRecoveryInFlight) return;
    _errorRecoveryInFlight = true;
    try {
      await _handleStreamErrorInner(message);
    } finally {
      _errorRecoveryInFlight = false;
    }
  }

  Future<void> _handleStreamErrorInner(String message) async {
    // 错误事件绑定到最近一次物理 open 的代次/曲目：迟到的旧歌错误
    // （代次或曲目与当前不一致）直接丢弃，不写到新歌上、也不触发
    // 新歌的备用 URL 逻辑。播放中途的错误没有新 open，代次仍是当前
    // 曲目的，照常处理。
    final generation = _openGeneration;
    if (generation != _playGeneration) return;
    if (_openTrackId != state.currentTrack?.id) return;
    // 新歌还在解析（loading）时到达的 error 多半是上一首迟到的事件，
    // 不要把错误写到新歌上。
    if (state.loading) return;
    bool isCurrent() =>
        mounted &&
        generation == _playGeneration &&
        generation == _openGeneration;
    // 万一某台设备的 libmpv 不支持滤镜：宁可不加音效，也要保证能正常播放
    if (message.toLowerCase().contains('filter') && !_effectFailed) {
      _effectFailed = true;
      try {
        final platform = _player.platform;
        if (platform is NativePlayer) await platform.setProperty('af', '');
      } catch (_) {}
      if (!isCurrent()) return;
      if (state.currentTrack != null && state.index >= 0) {
        await _playIndex(state.index, countPlay: false, autoplay: state.playing);
        return;
      }
    }
    final stream = _currentStream;
    if (stream != null && _backupIndex < stream.backupUrls.length) {
      final url = stream.backupUrls[_backupIndex++];
      try {
        if (!isCurrent() || !identical(_currentStream, stream)) return;
        // 按当前播放意图打开：用户已暂停时备用 URL 不得自己响起来。
        await _openSerialized(
          Media(url, httpHeaders: stream.headers),
          play: state.playing,
          generation: generation,
          trackId: _openTrackId,
        );
        // 打开成功或已被切歌作废都不再走下面的错误状态。
        return;
      } catch (_) {
        if (!isCurrent()) return;
      }
    }
    if (!isCurrent()) return;
    state = state.copyWith(loading: false, error: message);
  }

  final MusicSource _source;
  final void Function(Track track)? onTrackPlayed;
  late final Player _player;
  Timer? _sleepTimer;
  StreamInfo? _currentStream;
  int _backupIndex = 0;
  bool _resumeAfterInterruption = false;
  bool _pausingForInterruption = false;
  bool _manualPauseDuringInterruption = false;
  bool _effectFailed = false;
  final Set<String> _manualNext = <String>{};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final math.Random _random = math.Random();
  // 随机模式本轮已播过的曲目 id（含当前曲）：播完一轮前不重复选，
  // LoopMode.none 时一轮播完即停止，LoopMode.all 时重开一轮。
  final Set<String> _shufflePlayed = <String>{};
  // 实际播放历史（曲目 id 栈，末尾是当前曲）：随机模式 previous 回到真正
  // 上一首。队列被改动时按 id 在当前队列里重新定位，找不到就跳过。
  final List<String> _playHistory = <String>[];
  bool _suppressHistoryPush = false;
  Duration _buffered = Duration.zero;
  DateTime? _lastHandlerSync;
  Timer? _handlerSyncTimer;
  // 播放代次：每次切歌/换队列/停止递增。await 回来后代次变了说明用户
  // 已经切走，旧请求的结果（状态、历史、错误）一律丢弃，不覆盖新歌。
  int _playGeneration = 0;
  // 物理 open 串行链：所有 _player.open（及 stop）排队执行，快速连切时
  // 旧 open 不得在新 open 之后落到播放器上覆盖新歌；排队期间代次已
  // 过期的请求在真正执行前直接放弃，连 open 都不发。
  Future<void> _openChain = Future<void>.value();
  // 最近一次物理 open 的代次/曲目：error 事件靠它判断属于哪首歌。
  int _openGeneration = -1;
  String? _openTrackId;
  bool _errorRecoveryInFlight = false;

  /// 串行化物理 open。返回 true 表示已打开且仍是当前代次；
  /// 代次过期（排队中被更新的切歌/停止作废）返回 false 且不发 open。
  /// open 本身抛错且仍是当前代次时向上抛，交给调用方写错误状态；
  /// 过期请求的错误吞掉，避免旧歌的失败覆盖新歌。
  Future<bool> _openSerialized(
    Media media, {
    required bool play,
    required int generation,
    required String? trackId,
  }) async {
    var opened = false;
    Object? openError;
    StackTrace? openStack;
    final task = _openChain.then((_) async {
      if (!mounted || generation != _playGeneration) return;
      _openGeneration = generation;
      _openTrackId = trackId;
      try {
        await _player.open(media, play: play);
        opened = mounted && generation == _playGeneration;
      } catch (error, stack) {
        openError = error;
        openStack = stack;
      }
    });
    // 链本身永不带错完成，后续 open 不被前一个的失败毒化。
    _openChain = task;
    await task;
    if (openError != null) {
      if (mounted && generation == _playGeneration) {
        Error.throwWithStackTrace(openError!, openStack!);
      }
      return false;
    }
    return opened;
  }

  Future<void> playTracks(List<Track> tracks, int startIndex) async {
    if (tracks.isEmpty) return;
    // 先递增代次作废上一首还在解析的请求；展开期间用户又点了别的歌，
    // 本次结果过期，直接丢弃，不覆盖新队列。
    final generation = ++_playGeneration;
    final safeIndex = startIndex.clamp(0, tracks.length - 1);
    final clicked = tracks[safeIndex];
    var expanded = <Track>[clicked];
    try {
      expanded = await _source.expandTrack(clicked);
    } catch (_) {}
    if (!mounted || generation != _playGeneration) return;
    if (expanded.isEmpty) expanded = [clicked];
    // 多分P展开后定位到用户实际点的那一 P（按 cid → id → bvid+page 匹配），
    // 而不是永远从展开结果的第一项（P1）开始播。
    var offset = -1;
    if (clicked.cid != null) {
      offset = expanded.indexWhere((t) => t.cid == clicked.cid);
    }
    if (offset < 0) offset = expanded.indexWhere((t) => t.id == clicked.id);
    if (offset < 0 && clicked.bvid != null) {
      offset = expanded.indexWhere(
          (t) => t.bvid == clicked.bvid && t.page == clicked.page);
    }
    if (offset < 0) offset = 0;
    final queue = <Track>[
      ...tracks.sublist(0, safeIndex),
      ...expanded,
      ...tracks.sublist(safeIndex + 1),
    ];
    final playIndex = safeIndex + offset;
    // 换了新队列：随机已播集合、播放历史、「下一首播放」标记全部重置，
    // 避免旧队列的 id 污染新队列的随机与上一首逻辑。
    _shufflePlayed.clear();
    _playHistory.clear();
    _manualNext.clear();
    state = state.copyWith(
      queue: queue,
      index: playIndex,
      clearError: true,
    );
    _pushQueue();
    await _playIndex(playIndex);
  }

  /// 下一首播放：插入到当前播放位置之后；随机模式下也排在下一首。
  /// 返回是否插入成功。
  bool playNext(Track track) {
    final queue = [...state.queue];
    if (queue.isEmpty || state.index < 0) {
      queue.add(track);
      state = state.copyWith(queue: queue, index: 0);
      _pushQueue();
      _playIndex(0);
      return true;
    }
    final current = queue[state.index];
    var newIndex = state.index;
    // 同一首歌不重复入队（除非就是当前这首，这时移到下一首位置）
    if (current.id != track.id) {
      final existing = queue.indexWhere((t) => t.id == track.id);
      if (existing >= 0) {
        queue.removeAt(existing);
        if (existing < state.index) {
          // 从当前曲之前移走一首：当前曲整体左移一位，index 必须跟着减 1，
          // 否则界面显示的当前曲与实际播放错位。插入点是新 index 的下一位。
          newIndex = state.index - 1;
        }
        queue.insert(newIndex + 1, track);
      } else {
        queue.insert(state.index + 1, track);
      }
      _manualNext.add(track.id);
    }
    state = state.copyWith(queue: queue, index: newIndex);
    _pushQueue();
    return true;
  }

  /// 立即播放并替换队列（用于“立即播放”单曲）。
  Future<void> playSingle(Track track) async {
    await playTracks([track], 0);
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    state = state.copyWith(index: index, clearError: true);
    await _playIndex(index);
  }

  /// 播放队列中 index 处的曲目。返回 false 表示本次请求已被更新的
  /// 切歌/停止作废（代次过期），调用方不应再做 seek/暂停等后续动作。
  /// [autoplay] 为 false 时只打开不播放（暂停状态下重开当前曲用），
  /// 避免先出声再 pause 的短暂声响。
  Future<bool> _playIndex(int index,
      {bool countPlay = true, bool autoplay = true}) async {
    if (index < 0 || index >= state.queue.length) return false;
    final generation = ++_playGeneration;
    bool isCurrent() => mounted && generation == _playGeneration;
    final track = state.queue[index];
    _manualNext.remove(track.id);
    // 记录实际播放：随机已播集合与历史栈都在选曲时同步登记，
    // previous 回退时用 _suppressHistoryPush 避免把目标曲重复压栈。
    _shufflePlayed.add(track.id);
    if (_suppressHistoryPush) {
      _suppressHistoryPush = false;
    } else if (_playHistory.isEmpty || _playHistory.last != track.id) {
      _playHistory.add(track.id);
      if (_playHistory.length > 200) {
        _playHistory.removeRange(0, _playHistory.length - 200);
      }
    }
    _currentStream = null;
    _buffered = Duration.zero;
    _backupIndex = 0;
    // 切歌作废进行中的 fade-out 暂停（其代次已随 _cancelFade 过期，
    // 迟到的 pause 不会落下），pending 标记一并清掉。
    _pendingFadePause = false;
    state = state.copyWith(
      index: index,
      loading: true,
      position: Duration.zero,
      duration: track.duration ?? Duration.zero,
      qualityLabel: '解析中...',
      clearError: true,
    );
    _syncHandler();
    try {
      // 先设好音效滤镜再 open：播放中改 mpv af 在 Android 上会
      // 报 “Audio filter initialized failed!” 并导致声音卡顿/消失
      await _applyEffect(_effectFailed ? '' : _effectiveFilter());
      if (!isCurrent()) return false;
      _cancelFade();
      try {
        await _player.setVolume(PlaybackPrefs.fadeInOut ? 0 : 100);
      } catch (_) {}
      if (!isCurrent()) return false;
      _fadeLevel = PlaybackPrefs.fadeInOut ? 0 : 1;
      final localPath = track.localPath;
      if (localPath != null && File(localPath).existsSync()) {
        final opened = await _openSerialized(
          Media(localPath),
          play: autoplay,
          generation: generation,
          trackId: track.id,
        );
        if (!opened || !isCurrent()) return false;
        state = state.copyWith(loading: false, qualityLabel: '本地文件');
      } else {
        final stream = await _source.resolveStream(track);
        // 解析期间用户已切歌：旧流不打开、不写状态、不记历史。
        if (!isCurrent()) return false;
        _currentStream = stream;
        final opened = await _openSerialized(
          Media(stream.url, httpHeaders: stream.headers),
          play: autoplay,
          generation: generation,
          trackId: track.id,
        );
        if (!opened || !isCurrent()) return false;
        state = state.copyWith(loading: false, qualityLabel: stream.qualityLabel);
      }
      if (countPlay) onTrackPlayed?.call(track);
      // 暂停重开时不淡入音量，等用户点播放时 play() 再淡入。
      if (autoplay) _fadeTo(1.0, ms: 320);
      _syncHandler();
      return true;
    } catch (error) {
      // 旧请求的错误同样不能覆盖新歌的状态。
      if (!isCurrent()) return false;
      state = state.copyWith(loading: false, error: error.toString());
      _syncHandler();
      return true;
    }
  }

  Future<void> applyEffectFilter(String filter) async {
    _effectFailed = false;
    // 播放中不直接改 mpv 的 af（Android 上会初始化失败导致静音），
    // 而是用新滤镜重开当前曲目并恢复进度。没在播时下次 open 前自然生效。
    if (state.currentTrack != null && state.index >= 0) {
      await reloadCurrent();
    }
  }

  /// 音效滤镜 + 音量均衡。
  /// Android 的 libmpv 只带 equalizer 滤波器，dynaudnorm 不存在，
  /// 因此音量均衡只在桌面端（Windows）拼接，Android 不加任何额外滤镜。
  String _effectiveFilter() {
    var f = AfFilterBus.current;
    if (!PlaybackPrefs.normalizeVolume || Platform.isAndroid) return f;
    const norm = 'dynaudnorm=f=250:g=15';
    if (f.startsWith('lavfi=[') && f.endsWith(']')) {
      return '${f.substring(0, f.length - 1)},$norm]';
    }
    return 'lavfi=[$norm]';
  }

  Future<void> _applyEffect(String filter) async {
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('af', filter);
      }
    } catch (_) {}
  }

  Future<void> reloadCurrent() async {
    if (state.index < 0 || state.index >= state.queue.length) return;
    final wasPlaying = state.playing;
    final position = state.position;
    final stillCurrent =
        await _playIndex(state.index, countPlay: false, autoplay: wasPlaying);
    // 重开期间用户切了歌：不要把旧进度 seek 到新歌上，也不要误暂停新歌。
    if (!stillCurrent || !mounted) return;
    if (position.inSeconds > 2) {
      await _player.seek(position);
    }
    if (!wasPlaying) {
      await _player.pause();
    }
  }

  Future<void> cycleSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 1.75, 2.0, 0.75];
    final idx = speeds.indexOf(state.speed);
    final next = speeds[(idx + 1) % speeds.length];
    try {
      await _player.setRate(next);
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(speed: next);
      // 速度变了立即同步，锁屏进度外推才不会按旧速度算。
      _syncHandler();
    }
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    if (duration == null) {
      if (mounted) state = state.copyWith(clearSleep: true);
      return;
    }
    if (mounted) state = state.copyWith(sleepAt: DateTime.now().add(duration));
    _sleepTimer = Timer(duration, () async {
      await pause();
      if (mounted) state = state.copyWith(clearSleep: true);
    });
  }

  // ── 淡入淡出 ──
  Timer? _fadeTimer;
  double _fadeLevel = 1.0;
  // 淡入淡出代次：每次开始/取消淡出都递增。fade-out 等待期间用户点
  // play（或 stop/切歌）会让代次过期，迟到的 pause 不得再落下去。
  int _fadeGeneration = 0;
  // play/pause 意图代次：后发的操作作废先发操作 await 之后的收尾
  // （如 play 完成后的淡入不得覆盖紧接着的 pause 淡出）。
  int _playPauseGeneration = 0;
  // 正在 fade-out 等待落 pause：此时 state.playing 仍为 true，
  // togglePlay 应把这次点击理解为「取消暂停」而不是再暂停一次。
  bool _pendingFadePause = false;

  void _cancelFade() {
    _fadeGeneration++;
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  void _fadeTo(double target, {int ms = 260}) {
    _cancelFade();
    final generation = _fadeGeneration;
    target = target.clamp(0.0, 1.0);
    if (!PlaybackPrefs.fadeInOut) {
      _fadeLevel = target;
      try {
        _player.setVolume(target * 100);
      } catch (_) {}
      return;
    }
    const steps = 12;
    final stepMs = (ms / steps).round().clamp(8, 120);
    final start = _fadeLevel;
    var i = 0;
    _fadeTimer = Timer.periodic(Duration(milliseconds: stepMs), (t) {
      if (generation != _fadeGeneration) {
        t.cancel();
        return;
      }
      i++;
      final v = (start + (target - start) * (i / steps)).clamp(0.0, 1.0);
      _fadeLevel = v;
      try {
        _player.setVolume(v * 100);
      } catch (_) {}
      if (i >= steps) {
        t.cancel();
        if (generation == _fadeGeneration) _fadeTimer = null;
      }
    });
  }

  /// 当前在线流是否已过期（或临近过期：bili_source 算 expiresAt 时
  /// 已提前扣了 60 秒安全边距，到点即视为需刷新）。本地文件播放时
  /// _currentStream 为 null，天然不受影响；expiresAt 未知时不刷新，
  /// 维持原有「播到报错走备用 URL」的兜底。
  bool get _currentStreamExpired {
    final expiresAt = _currentStream?.expiresAt;
    return expiresAt != null && !expiresAt.isAfter(DateTime.now());
  }

  @override
  Future<void> play() async {
    if (state.currentTrack == null) return;
    // 用户在中断期间手动恢复：中断结束时不要再重复 play。
    _resumeAfterInterruption = false;
    _manualPauseDuringInterruption = false;
    // 取消进行中的 fade-out 暂停：作废其代次，迟到的 pause 不落下，
    // 音量从当前淡出位置淡回满格。
    final intent = ++_playPauseGeneration;
    _pendingFadePause = false;
    _cancelFade();
    // 长时间暂停后流已过期：先重新解析同一曲目（reloadCurrent 保留
    // 进度、暂停态重开），再继续下面的 play，而不是拿过期 URL 硬播
    // 到报错。切歌/重播走 _playIndex 本就会重新解析，只有暂停恢复
    // 这条路径需要补检查；正在播放时不打断（缓冲还在走）。
    // 只刷新一次：新流若仍显示过期（服务端 deadline 已过），也照常
    // 尝试播放，走备用 URL/错误兜底，不循环重解析。
    if (!state.playing &&
        !state.loading &&
        state.index >= 0 &&
        _currentStreamExpired) {
      final trackId = state.currentTrack!.id;
      await reloadCurrent();
      // 刷新期间用户又点了 pause/stop：意图已被作废，不强行播放。
      if (!mounted || intent != _playPauseGeneration) return;
      // 刷新期间切了歌：新歌由它自己的 autoplay 逻辑决定，不插手。
      if (state.currentTrack?.id != trackId) return;
      // 重新解析失败已由 _playIndex 写好错误状态：停在这里让用户
      // 看到错误并可重试，不要再拿过期 URL 硬播或静默卡死。
      if (state.error != null) return;
    }
    await _player.play();
    // await 期间用户又点了 pause/stop：不要再淡入覆盖对方。
    if (intent != _playPauseGeneration) return;
    _fadeTo(1.0, ms: 240);
  }

  @override
  Future<void> pause() async {
    // 中断期间用户手动暂停（区别于中断触发的那次 pause）：
    // 中断结束时不得自动恢复，违背用户操作。
    if (_resumeAfterInterruption && !_pausingForInterruption) {
      _manualPauseDuringInterruption = true;
    }
    ++_playPauseGeneration;
    final fade = PlaybackPrefs.fadeInOut && state.playing;
    if (!fade) {
      _pendingFadePause = false;
      _cancelFade();
      await _player.pause();
      return;
    }
    _pendingFadePause = true;
    _fadeTo(0.0, ms: 180);
    final generation = _fadeGeneration;
    await Future<void>.delayed(const Duration(milliseconds: 180));
    // 等待期间用户点了 play（或 stop/切歌/再次 pause）：本次暂停
    // 已被更新的意图作废，绝不迟到落下把新播放掐掉。_pendingFadePause
    // 由作废方（play/stop/新 pause）负责维护，这里不碰。
    if (generation != _fadeGeneration) return;
    _pendingFadePause = false;
    await _player.pause();
  }

  @override
  Future<void> seekRelative(Duration offset) async {
    await seek(state.position + offset);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await playAt(index);
  }

  @override
  Future<void> stop() async {
    // 作废还在解析/打开的切歌请求，避免停止后旧请求又把歌播出来。
    _playGeneration++;
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _cancelFade();
    _pendingFadePause = false;
    _playPauseGeneration++;
    _currentStream = null;
    _backupIndex = 0;
    _buffered = Duration.zero;
    _resumeAfterInterruption = false;
    _manualPauseDuringInterruption = false;
    // stop 也进 open 串行链：正在执行的 open 先完成、排队的过期 open
    // 被代次检查放弃，最后 stop 落下，不会被迟到的 open 重新播起来。
    final task = _openChain.then((_) async {
      try {
        await _player.stop();
      } catch (_) {}
    });
    _openChain = task;
    await task;
    if (mounted) {
      state = state.copyWith(
        playing: false,
        loading: false,
        position: Duration.zero,
        duration: Duration.zero,
        qualityLabel: '',
        clearSleep: true,
      );
      _syncHandler();
    }
  }

  Future<void> togglePlay() async {
    if (state.currentTrack == null) return;
    // fade-out 暂停等待期间 playing 仍为 true，但用户意图已经是暂停，
    // 再点一次是取消暂停（恢复播放），不是重复暂停。
    if (state.playing && !_pendingFadePause) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) {
    // 系统媒体控件/拖动可能传超界位置：clamp 到 [0, duration]，
    // 避免 seek 到结尾误触发切歌或负位置报错。时长未知时只钳下限。
    var target = position;
    if (target < Duration.zero) target = Duration.zero;
    final duration = state.duration;
    if (duration > Duration.zero && target > duration) target = duration;
    return _player.seek(target);
  }

  @override
  Future<void> skipToNext() => next();

  @override
  Future<void> skipToPrevious() => previous();

  Future<void> next({bool auto = false}) async {
    if (state.queue.isEmpty) return;
    if (state.repeatMode == LoopMode.one && auto) {
      await _playIndex(state.index);
      return;
    }
    if (state.shuffle && state.queue.length > 1) {
      // 优先播放用户「下一首播放」插入的曲目，再随机
      final i = state.index;
      if (i + 1 < state.queue.length && _manualNext.contains(state.queue[i + 1].id)) {
        await _playIndex(i + 1);
        return;
      }
      // 本轮还没播过的候选（当前曲已在 _playIndex 时登记进已播集合）。
      var candidates = <int>[
        for (var j = 0; j < state.queue.length; j++)
          if (j != i && !_shufflePlayed.contains(state.queue[j].id)) j,
      ];
      if (candidates.isEmpty) {
        // 一轮已播完：自动播放且不循环时停止，不再无限随机；
        // 列表循环或用户手动点下一首则重开一轮。
        if (auto && state.repeatMode == LoopMode.none) {
          await stop();
          return;
        }
        _shufflePlayed.clear();
        if (i >= 0) _shufflePlayed.add(state.queue[i].id);
        candidates = <int>[
          for (var j = 0; j < state.queue.length; j++)
            if (j != i) j,
        ];
      }
      final nextIndex = candidates[_random.nextInt(candidates.length)];
      await _playIndex(nextIndex);
      return;
    }
    if (state.index + 1 < state.queue.length) {
      await _playIndex(state.index + 1);
    } else if (state.repeatMode == LoopMode.all) {
      await _playIndex(0);
    } else {
      await stop();
    }
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 4) {
      await _player.seek(Duration.zero);
      return;
    }
    if (state.shuffle) {
      // 随机模式回到实际播放的上一首：弹掉历史栈顶的当前曲，
      // 新栈顶就是上一首；已不在队列里的 id 直接跳过。
      while (_playHistory.isNotEmpty) {
        final currentId = _playHistory.removeLast();
        // 回退后这首视为本轮未播，之后 next 还能再随机到它。
        _shufflePlayed.remove(currentId);
        if (_playHistory.isEmpty) {
          // 没有上一首：当前曲仍算本轮已播，避免之后短期内重复随机到。
          _shufflePlayed.add(currentId);
          break;
        }
        final targetId = _playHistory.last;
        final targetIndex =
            state.queue.indexWhere((t) => t.id == targetId);
        if (targetIndex < 0) continue;
        _suppressHistoryPush = true;
        await _playIndex(targetIndex);
        return;
      }
      await _player.seek(Duration.zero);
      return;
    }
    if (state.index > 0) {
      await _playIndex(state.index - 1);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  void cycleLoopMode() {
    final nextMode = switch (state.repeatMode) {
      LoopMode.none => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.none,
    };
    // 切换循环模式视为新的一轮，避免刚切到 none 就因已播满而立刻停止。
    _resetShuffleRound();
    state = state.copyWith(repeatMode: nextMode);
  }

  void toggleShuffle() {
    // 开启随机时从当前曲重新计一轮；关闭时清掉已播记录。
    _resetShuffleRound();
    state = state.copyWith(shuffle: !state.shuffle);
  }

  void _resetShuffleRound() {
    _shufflePlayed.clear();
    final current = state.currentTrack;
    if (current != null) _shufflePlayed.add(current.id);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// 从播放队列移除一项（当前正在播放的项不允许直接移除）。
  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.index) return;
    final removed = state.queue[index];
    final queue = [...state.queue]..removeAt(index);
    final newIndex = index < state.index ? state.index - 1 : state.index;
    // 队列里再没有同 id 曲目时，同步清掉随机已播/下一首标记，
    // 避免残留 id 让之后同 id 的歌被误判已播。
    if (!queue.any((t) => t.id == removed.id)) {
      _shufflePlayed.remove(removed.id);
      _manualNext.remove(removed.id);
    }
    state = state.copyWith(queue: queue, index: newIndex);
    _pushQueue();
    _syncHandler();
  }

  Future<void> clearQueue() async {
    await stop();
    _shufflePlayed.clear();
    _playHistory.clear();
    _manualNext.clear();
    state = state.copyWith(queue: const [], index: -1, clearError: true);
    _pushQueue();
    // currentTrack 已为 null：_syncHandler 会清除通知栏的旧歌信息。
    _syncHandler();
  }

  void _pushQueue() {
    try {
      PlayerAudioService.handler.setQueueTracks(state.queue);
    } catch (_) {}
  }

  /// 立即同步通知栏（切歌/播放状态/时长变化时调用）。
  void _syncHandler() {
    _handlerSyncTimer?.cancel();
    _handlerSyncTimer = null;
    _lastHandlerSync = DateTime.now();
    final track = state.currentTrack;
    try {
      if (track == null) {
        // 队列已清空：通知栏不能再残留旧歌和播放按钮。
        PlayerAudioService.handler.clearNowPlaying();
        return;
      }
      final duration = state.duration;
      var buffered = _buffered;
      if (buffered < Duration.zero) buffered = Duration.zero;
      if (duration > Duration.zero && buffered > duration) {
        buffered = duration;
      }
      PlayerAudioService.handler.updateNowPlaying(
        track: track,
        playing: state.playing,
        loading: state.loading,
        position: state.position,
        duration: duration,
        buffered: buffered,
        speed: state.speed,
        index: state.index,
        total: state.queue.length,
      );
    } catch (_) {}
  }

  /// position/buffer 高频更新时节流到约 1 秒同步一次通知栏；
  /// 期间的最后一次更新由定时器补发，不会丢最终进度。
  void _syncHandlerThrottled() {
    final last = _lastHandlerSync;
    final now = DateTime.now();
    if (last == null || now.difference(last) >= const Duration(seconds: 1)) {
      _syncHandler();
      return;
    }
    _handlerSyncTimer ??= Timer(
      const Duration(seconds: 1) - now.difference(last),
      () {
        _handlerSyncTimer = null;
        if (mounted) _syncHandler();
      },
    );
  }

  Future<void> _onCompleted() async {
    await next(auto: true);
  }

  @override
  void dispose() {
    _playGeneration++;
    _sleepTimer?.cancel();
    _cancelFade();
    _handlerSyncTimer?.cancel();
    _handlerSyncTimer = null;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    try {
      PlayerAudioService.handler.detachTarget(this);
    } catch (_) {}
    _player.dispose();
    super.dispose();
  }
}

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerState>((ref) {
  return PlayerController(
    ref.read(primarySourceProvider),
    onTrackPlayed: (track) async {
      final effects = ref.read(effectsControllerProvider);
      if (effects.isAi && effects.aiTuning?.trackId != track.id) {
        // AI 调音针对单曲，切歌后自动关闭
        ref.read(effectsControllerProvider.notifier).selectPreset('off');
      }
      ref.read(historyControllerProvider.notifier).add(track);
      await _autoCacheIfFrequent(ref, track);
    },
  );
});


/// 边听边存：同一首歌播放满 3 次后自动缓存（仅当开关开启时）。
Future<void> _autoCacheIfFrequent(Ref ref, Track track) async {
  if (!PlaybackPrefs.autoCacheFrequent) return;
  if (track.localPath != null && track.localPath!.isNotEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> counts = {};
    final raw = prefs.getString('play_counts_v1');
    if (raw != null && raw.isNotEmpty) {
      final v = jsonDecode(raw);
      if (v is Map) counts = Map<String, dynamic>.from(v);
    }
    final n = (counts[track.id] as num?)?.toInt() ?? 0;
    counts[track.id] = n + 1;
    // 只保留最近 300 条计数，避免无限增长
    if (counts.length > 300) {
      final entries = counts.entries.toList()
        ..sort((a, b) => ((b.value as num?) ?? 0).compareTo((a.value as num?) ?? 0));
      counts = Map.fromEntries(entries.take(300));
    }
    await prefs.setString('play_counts_v1', jsonEncode(counts));
    if (n + 1 < 3) return;
    final tasks = ref.read(downloadControllerProvider);
    final busy = tasks.any((t) =>
        t.track.id == track.id &&
        (t.status == DownloadStatus.queued ||
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.done));
    if (busy) return;
    await ref.read(downloadControllerProvider.notifier).downloadTrack(
          track,
          quality: ref.read(settingsControllerProvider),
          purify: false,
        );
  } catch (_) {}
}
