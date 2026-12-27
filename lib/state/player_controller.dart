import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
    _player.stream.playing.listen((playing) {
      if (!mounted) return;
      state = state.copyWith(playing: playing);
      _syncHandler();
    });
    _player.stream.position.listen((position) {
      if (!mounted) return;
      state = state.copyWith(position: position);
      _syncHandler();
    });
    _player.stream.duration.listen((duration) {
      if (!mounted) return;
      state = state.copyWith(duration: duration);
      _syncHandler();
    });
    _player.stream.completed.listen((done) {
      if (done && mounted) _onCompleted();
    });
    _player.stream.error.listen(_handleStreamError);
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
      session.interruptionEventStream.listen((event) {
        if (event.begin) {
          _resumeAfterInterruption = state.playing;
          if (state.playing && PlaybackPrefs.externalAudioFocus) pause();
        } else {
          if (_resumeAfterInterruption) play();
          _resumeAfterInterruption = false;
        }
      });
      // 拔出耳机 / 断开蓝牙：按设置自动暂停
      session.becomingNoisyEventStream.listen((_) {
        if (state.playing && PlaybackPrefs.externalAutoPause) pause();
      });
    } catch (_) {}
  }

  Future<void> _handleStreamError(String message) async {
    if (!mounted || message.isEmpty) return;
    // 万一某台设备的 libmpv 不支持滤镜：宁可不加音效，也要保证能正常播放
    if (message.toLowerCase().contains('filter') && !_effectFailed) {
      _effectFailed = true;
      try {
        final platform = _player.platform;
        if (platform is NativePlayer) await platform.setProperty('af', '');
      } catch (_) {}
      if (state.currentTrack != null && state.index >= 0) {
        await _playIndex(state.index, countPlay: false);
        return;
      }
    }
    final stream = _currentStream;
    if (stream != null && _backupIndex < stream.backupUrls.length) {
      final url = stream.backupUrls[_backupIndex++];
      try {
        await _player.open(Media(url, httpHeaders: stream.headers), play: true);
        return;
      } catch (_) {}
    }
    state = state.copyWith(loading: false, error: message);
  }

  final MusicSource _source;
  final void Function(Track track)? onTrackPlayed;
  late final Player _player;
  Timer? _sleepTimer;
  StreamInfo? _currentStream;
  int _backupIndex = 0;
  bool _resumeAfterInterruption = false;
  bool _effectFailed = false;
  final Set<String> _manualNext = <String>{};

  Future<void> playTracks(List<Track> tracks, int startIndex) async {
    if (tracks.isEmpty) return;
    final safeIndex = startIndex.clamp(0, tracks.length - 1);
    var expanded = <Track>[tracks[safeIndex]];
    try {
      expanded = await _source.expandTrack(tracks[safeIndex]);
    } catch (_) {}
    final queue = <Track>[
      ...tracks.sublist(0, safeIndex),
      ...expanded,
      ...tracks.sublist(safeIndex + 1),
    ];
    state = state.copyWith(
      queue: queue,
      index: safeIndex,
      clearError: true,
    );
    _pushQueue();
    await _playIndex(safeIndex);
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
    // 同一首歌不重复入队（除非就是当前这首，这时移到下一首位置）
    if (current.id != track.id) {
      final existing = queue.indexWhere((t) => t.id == track.id);
      if (existing >= 0) {
        queue.removeAt(existing);
        final insertAt = state.index + 1 > queue.length ? queue.length : state.index + 1;
        queue.insert(insertAt, track);
      } else {
        queue.insert(state.index + 1, track);
      }
      _manualNext.add(track.id);
    }
    state = state.copyWith(queue: queue);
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

  Future<void> _playIndex(int index, {bool countPlay = true}) async {
    final track = state.queue[index];
    _manualNext.remove(track.id);
    _currentStream = null;
    _backupIndex = 0;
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
      _cancelFade();
      try {
        await _player.setVolume(PlaybackPrefs.fadeInOut ? 0 : 100);
      } catch (_) {}
      _fadeLevel = PlaybackPrefs.fadeInOut ? 0 : 1;
      final localPath = track.localPath;
      if (localPath != null && File(localPath).existsSync()) {
        await _player.open(Media(localPath), play: true);
        if (mounted) state = state.copyWith(loading: false, qualityLabel: '本地文件');
      } else {
        final stream = await _source.resolveStream(track);
        _currentStream = stream;
        await _player.open(Media(stream.url, httpHeaders: stream.headers), play: true);
        if (mounted) {
          state = state.copyWith(loading: false, qualityLabel: stream.qualityLabel);
        }
      }
      if (countPlay) onTrackPlayed?.call(track);
      _fadeTo(1.0, ms: 320);
      if (mounted) {
        _syncHandler();
      }
    } catch (error) {
      if (mounted) {
        state = state.copyWith(loading: false, error: error.toString());
        _syncHandler();
      }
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
    await _playIndex(state.index, countPlay: false);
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
    if (mounted) state = state.copyWith(speed: next);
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

  void _cancelFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  void _fadeTo(double target, {int ms = 260}) {
    _cancelFade();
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
      i++;
      final v = (start + (target - start) * (i / steps)).clamp(0.0, 1.0);
      _fadeLevel = v;
      try {
        _player.setVolume(v * 100);
      } catch (_) {}
      if (i >= steps) {
        t.cancel();
        _fadeTimer = null;
      }
    });
  }

  @override
  Future<void> play() async {
    if (state.currentTrack == null) return;
    await _player.play();
    _fadeTo(1.0, ms: 240);
  }

  @override
  Future<void> pause() async {
    final fade = PlaybackPrefs.fadeInOut && state.playing;
    if (fade) {
      _fadeTo(0.0, ms: 180);
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
    await _player.pause();
  }

  Future<void> seekRelative(Duration offset) async {
    final max = state.duration.inMilliseconds;
    var ms = state.position.inMilliseconds + offset.inMilliseconds;
    if (ms < 0) ms = 0;
    if (max > 0 && ms > max) ms = max;
    await _player.seek(Duration(milliseconds: ms));
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await playAt(index);
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    if (mounted) {
      state = state.copyWith(playing: false, position: Duration.zero);
      _syncHandler();
    }
  }

  Future<void> togglePlay() async {
    if (state.currentTrack == null) return;
    if (state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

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
      var nextIndex = state.index;
      while (nextIndex == state.index) {
        nextIndex = DateTime.now().microsecondsSinceEpoch % state.queue.length;
      }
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
    state = state.copyWith(repeatMode: nextMode);
  }

  void toggleShuffle() {
    state = state.copyWith(shuffle: !state.shuffle);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// 从播放队列移除一项（当前正在播放的项不允许直接移除）。
  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.index) return;
    final queue = [...state.queue]..removeAt(index);
    final newIndex = index < state.index ? state.index - 1 : state.index;
    state = state.copyWith(queue: queue, index: newIndex);
    _pushQueue();
    _syncHandler();
  }

  Future<void> clearQueue() async {
    await stop();
    state = state.copyWith(queue: const [], index: -1, clearError: true);
    _pushQueue();
  }

  void _pushQueue() {
    try {
      PlayerAudioService.handler.setQueueTracks(state.queue);
    } catch (_) {}
  }

  void _syncHandler() {
    final track = state.currentTrack;
    if (track == null) return;
    try {
      PlayerAudioService.handler.updateNowPlaying(
        track: track,
        playing: state.playing,
        loading: state.loading,
        position: state.position,
        duration: state.duration,
        index: state.index,
        total: state.queue.length,
      );
    } catch (_) {}
  }

  Future<void> _onCompleted() async {
    await next(auto: true);
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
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
