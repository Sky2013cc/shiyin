import 'package:audio_service/audio_service.dart';
import '../core/models/track.dart';

abstract interface class PlayerCommandTarget {
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> skipToNext();
  Future<void> skipToPrevious();
}

class ShiyinAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  PlayerCommandTarget? _target;

  void attachTarget(PlayerCommandTarget target) {
    _target = target;
  }

  void detachTarget(PlayerCommandTarget target) {
    if (identical(_target, target)) _target = null;
  }

  @override
  Future<void> play() async => _target?.play();

  @override
  Future<void> pause() async => _target?.pause();

  @override
  Future<void> stop() async => _target?.stop();

  @override
  Future<void> seek(Duration position) async => _target?.seek(position);

  @override
  Future<void> skipToNext() async => _target?.skipToNext();

  @override
  Future<void> skipToPrevious() async => _target?.skipToPrevious();

  void setQueueTracks(List<Track> tracks) {
    final items = tracks
        .map((track) => MediaItem(
              id: track.id,
              album: '拾音',
              title: track.title,
              artist: track.artist,
              artUri: track.coverUrl == null ? null : Uri.tryParse(track.coverUrl!),
              duration: track.duration,
            ))
        .toList(growable: false);
    queue.add(items);
  }

  void updateNowPlaying({
    required Track track,
    required bool playing,
    required bool loading,
    required Duration position,
    required Duration duration,
    required int index,
    required int total,
  }) {
    mediaItem.add(MediaItem(
      id: track.id,
      album: '拾音',
      title: track.title,
      artist: track.artist,
      artUri: track.coverUrl == null ? null : Uri.tryParse(track.coverUrl!),
      duration: duration > Duration.zero ? duration : track.duration,
    ));

    final controls = <MediaControl>[
      if (index > 0) MediaControl.skipToPrevious,
      playing ? MediaControl.pause : MediaControl.play,
      if (index + 1 < total) MediaControl.skipToNext,
      MediaControl.stop,
    ];
    final compact = <int>[];
    for (var i = 0; i < controls.length; i++) {
      final action = controls[i].action;
      if (action == MediaAction.skipToPrevious ||
          action == MediaAction.play ||
          action == MediaAction.pause ||
          action == MediaAction.skipToNext) {
        compact.add(i);
      }
    }
    playbackState.add(PlaybackState(
      controls: controls,
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.play,
        MediaAction.pause,
        MediaAction.stop,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      androidCompactActionIndices: compact.take(3).toList(growable: false),
      processingState: loading
          ? AudioProcessingState.loading
          : AudioProcessingState.ready,
      playing: playing,
      updatePosition: position,
      bufferedPosition: duration,
      speed: 1.0,
      queueIndex: index,
    ));
  }
}

class PlayerAudioService {
  PlayerAudioService._();
  static ShiyinAudioHandler? _handler;

  static ShiyinAudioHandler get handler {
    final value = _handler;
    if (value == null) {
      throw StateError('AudioService has not been initialized.');
    }
    return value;
  }

  static Future<void> ensureInitialized() async {
    if (_handler != null) return;
    final AudioHandler audioHandler = await AudioService.init(
      builder: ShiyinAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'app.shiyin.music.playback',
        androidNotificationChannelName: '拾音播放',
        // 暂停时也保持前台服务存活，配合锁屏/后台播放保活
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
        androidNotificationIcon: 'mipmap/ic_launcher',
      ),
    );
    _handler = audioHandler as ShiyinAudioHandler;
  }
}
