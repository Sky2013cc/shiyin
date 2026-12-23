import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import '../core/models/track.dart';
import '../core/source/source_api.dart';
import 'providers.dart';

enum RepeatMode { none, all, one }

class PlayerState {
  final List<Track> queue;
  final int index;
  final bool playing;
  final bool loading;
  final Duration position;
  final Duration duration;
  final RepeatMode repeatMode;
  final bool shuffle;
  final String? error;

  const PlayerState({
    this.queue = const [],
    this.index = -1,
    this.playing = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.repeatMode = RepeatMode.none,
    this.shuffle = false,
    this.error,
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
    RepeatMode? repeatMode,
    bool? shuffle,
    String? error,
    bool clearError = false,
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
    );
  }
}

class PlayerController extends StateNotifier<PlayerState> {
  PlayerController(this._source) : super(const PlayerState()) {
    _player = Player();
    _player.stream.playing.listen((playing) {
      if (mounted) state = state.copyWith(playing: playing);
    });
    _player.stream.position.listen((position) {
      if (mounted) state = state.copyWith(position: position);
    });
    _player.stream.duration.listen((duration) {
      if (mounted) state = state.copyWith(duration: duration);
    });
    _player.stream.completed.listen((done) {
      if (done && mounted) _onCompleted();
    });
    _player.stream.error.listen((message) {
      if (mounted && message.isNotEmpty) {
        state = state.copyWith(loading: false, error: message);
      }
    });
  }

  final MusicSource _source;
  late final Player _player;

  Future<void> playTracks(List<Track> tracks, int startIndex) async {
    if (tracks.isEmpty) return;
    final safeIndex = startIndex.clamp(0, tracks.length - 1);
    state = state.copyWith(
      queue: List<Track>.from(tracks),
      index: safeIndex,
      clearError: true,
    );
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
      clearError: true,
    );
    try {
      final stream = await _source.resolveStream(track);
      await _player.open(Media(stream.url, httpHeaders: stream.headers), play: true);
      if (mounted) state = state.copyWith(loading: false);
    } catch (error) {
      if (mounted) {
        state = state.copyWith(loading: false, error: error.toString());
      }
    }
  }

  Future<void> togglePlay() async {
    if (state.currentTrack == null) return;
    if (state.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> next({bool auto = false}) async {
    if (state.queue.isEmpty) return;
    if (state.repeatMode == RepeatMode.one && auto) {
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
    } else if (state.repeatMode == RepeatMode.all) {
      await _playIndex(0);
    } else {
      await _player.stop();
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

  void cycleRepeatMode() {
    final nextMode = switch (state.repeatMode) {
      RepeatMode.none => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.none,
    };
    state = state.copyWith(repeatMode: nextMode);
  }

  void toggleShuffle() {
    state = state.copyWith(shuffle: !state.shuffle);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<void> _onCompleted() async {
    await next(auto: true);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}

final playerControllerProvider =
    StateNotifierProvider<PlayerController, PlayerState>((ref) {
  return PlayerController(ref.read(primarySourceProvider));
});
