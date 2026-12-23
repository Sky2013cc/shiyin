import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/lyric.dart';
import '../../core/models/track.dart';
import '../downloads/download_controller.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = state.currentTrack;
    if (track == null) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.music_note_outlined, size: 72),
              SizedBox(height: 12),
              Text('还没有在播的歌曲'),
            ],
          ),
        ),
      );
    }
    final maxMs = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds
        : (track.duration?.inMilliseconds ?? 1);
    final posMs = state.position.inMilliseconds.clamp(0, maxMs).toDouble();
    return Scaffold(
      appBar: AppBar(
        title: const Text('正在播放'),
        actions: [
          IconButton(
            tooltip: '下载',
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: () {
              ref.read(downloadControllerProvider.notifier).downloadTrack(track);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已加入下载队列')),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: [
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 220,
                height: 220,
                child: track.coverUrl == null
                    ? Container(
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.music_note, size: 72),
                      )
                    : Image.network(
                        track.coverUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.music_note, size: 72),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  state.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 6),
            Slider(
              value: posMs.toDouble(),
              max: maxMs.toDouble(),
              onChanged: (value) {
                controller.seek(Duration(milliseconds: value.round()));
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmt(state.position)),
                Text(_fmt(Duration(milliseconds: maxMs))),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.shuffle,
                    color: state.shuffle
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  onPressed: controller.toggleShuffle,
                ),
                IconButton(
                  iconSize: 34,
                  icon: const Icon(Icons.skip_previous),
                  onPressed: controller.previous,
                ),
                IconButton(
                  iconSize: 52,
                  icon: Icon(
                    state.loading
                        ? Icons.hourglass_top
                        : (state.playing ? Icons.pause_circle : Icons.play_circle),
                  ),
                  onPressed: state.loading ? null : controller.togglePlay,
                ),
                IconButton(
                  iconSize: 34,
                  icon: const Icon(Icons.skip_next),
                  onPressed: controller.next,
                ),
                IconButton(
                  icon: Icon(
                    state.repeatMode == LoopMode.one
                        ? Icons.repeat_one
                        : Icons.repeat,
                    color: state.repeatMode == LoopMode.none
                        ? null
                        : Theme.of(context).colorScheme.primary,
                  ),
                  onPressed: controller.cycleLoopMode,
                ),
              ],
            ),
            const Divider(),
            Expanded(child: LyricsView(track: track)),
          ],
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({super.key, required this.track});
  final Track track;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  Future<Lyric?>? _future;
  final ScrollController _scrollController = ScrollController();
  int _lastActive = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) {
      _lastActive = -1;
      _load();
    }
  }

  void _load() {
    _future = ref.read(lyricsServiceProvider).fetchLyrics(widget.track);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    final theme = Theme.of(context);
    return FutureBuilder<Lyric?>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final lyric = snapshot.data;
        if (lyric == null || lyric.isEmpty) {
          return const Center(child: Text('没有找到歌词'));
        }
        int active = -1;
        if (lyric.synced) {
          for (var i = 0; i < lyric.lines.length; i++) {
            if (lyric.lines[i].time <= position) {
              active = i;
            } else {
              break;
            }
          }
          if (active != _lastActive) {
            _lastActive = active;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!_scrollController.hasClients || active < 0) return;
              final target = (active * 44.0).clamp(
                0.0,
                _scrollController.position.maxScrollExtent,
              );
              _scrollController.animateTo(
                target,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              );
            });
          }
        }
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: lyric.lines.length,
          itemBuilder: (context, index) {
            final isActive = index == active;
            return SizedBox(
              height: 44,
              child: Center(
                child: Text(
                  lyric.lines[index].text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: isActive ? 17 : 14,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    color: isActive
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
