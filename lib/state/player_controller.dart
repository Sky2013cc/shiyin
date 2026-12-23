import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import '../core/models/track.dart';
import '../core/source/source_api.dart';
import 'audio_handler.dart';
import 'providers.dart';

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
    );
  }
}

class PlayerController extends StateNotifier<PlayerState>
    implements PlayerCommandTarget {
  PlayerController(this._source) : super(const PlayerState()) {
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
    _player.stream.error.listen((message) {
      if (mounted && message.isNotEmpty) {
        state = state.copyWith(loading: false, error: message);
      }
    });
    try {
      PlayerAudioService.handler.attachTarget(this);
    } catch (_) {}
  }

  final MusicSource _source;
  late final Player _player;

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

  Future<void> playAt(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    state = state.copyWith(index: index, clearError: true);
    await _playIndex(index);
  }

  Future<void> _playIndex(int index) async {
    final track = state.queue[index];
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
      final localPath = track.localPath;
      if (localPath != null && File(localPath).existsSync()) {
        await _player.open(Media(localPath), play: true);
        if (mounted) state = state.copyWith(loading: false, qualityLabel: '本地文件');
      } else {
        final stream = await _source.resolveStream(track);
        await _player.open(Media(stream.url, httpHeaders: stream.headers), play: true);
        if (mounted) {
          state = state.copyWith(loading: false, qualityLabel: stream.qualityLabel);
        }
      }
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

  Future<void> reloadCurrent() async {
    if (state.index >= 0 && state.index < state.queue.length) {
      await _playIndex(state.index);
    }
  }

  @override
  Future<void> play() async {
    if (state.currentTrack == null) return;
    await _player.play();
  }

  @override
  Future<void> pause() async {
    await _player.pause();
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
    try {
      PlayerAudioService.handler.detachTarget(this);
    } catch (_) {}
    _player.dispose();
    super.dispose();
  }
}

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerState>((ref) {
  return PlayerController(ref.read(primarySourceProvider));
});
