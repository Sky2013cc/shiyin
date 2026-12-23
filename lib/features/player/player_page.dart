import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/lyric.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../downloads/download_controller.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = state.currentTrack;
    final scheme = Theme.of(context).colorScheme;
    if (track == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Glass(
                width: 108,
                height: 108,
                borderRadius: 40,
                child: Icon(Icons.music_note_rounded, size: 52, color: scheme.primary),
              ),
              const SizedBox(height: 16),
              Text('还没有在播的歌曲',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      )),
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
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('正在播放', style: Theme.of(context).textTheme.headlineMedium),
                ),
                Glass(
                  width: 44,
                  height: 44,
                  borderRadius: 22,
                  onTap: () {
                    ref.read(downloadControllerProvider.notifier).downloadTrack(track);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已加入下载队列')),
                    );
                  },
                  child: const Icon(Icons.download_for_offline_outlined, size: 22),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: 196,
              height: 196,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(36),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.28),
                    blurRadius: 34,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: track.coverUrl == null
                    ? Container(
                        color: scheme.primaryContainer,
                        child: Icon(Icons.music_note_rounded,
                            size: 72, color: scheme.onPrimaryContainer),
                      )
                    : Image.network(
                        track.coverUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: scheme.primaryContainer,
                          child: Icon(Icons.music_note_rounded,
                              size: 72, color: scheme.onPrimaryContainer),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    )),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(state.error!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: scheme.error, fontSize: 12)),
              ),
            const SizedBox(height: 8),
            Glass(
              borderRadius: 30,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Column(
                children: [
                  Slider(
                    value: posMs.toDouble(),
                    max: maxMs.toDouble(),
                    onChanged: (value) {
                      controller.seek(Duration(milliseconds: value.round()));
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_fmt(state.position),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                )),
                        Text(_fmt(Duration(milliseconds: maxMs)),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                )),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.shuffle_rounded,
                          color: state.shuffle ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                        onPressed: controller.toggleShuffle,
                      ),
                      IconButton(
                        iconSize: 34,
                        icon: const Icon(Icons.skip_previous_rounded),
                        onPressed: controller.previous,
                      ),
                      Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primary,
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.35),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: IconButton(
                          iconSize: 36,
                          color: scheme.onPrimary,
                          icon: Icon(
                            state.loading
                                ? Icons.hourglass_top_rounded
                                : (state.playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded),
                          ),
                          onPressed: state.loading ? null : controller.togglePlay,
                        ),
                      ),
                      IconButton(
                        iconSize: 34,
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: () => controller.next(),
                      ),
                      IconButton(
                        icon: Icon(
                          state.repeatMode == LoopMode.one
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          color: state.repeatMode == LoopMode.none
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                        ),
                        onPressed: controller.cycleLoopMode,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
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
    final scheme = theme.colorScheme;
    return Glass(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: FutureBuilder<Lyric?>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final lyric = snapshot.data;
          if (lyric == null || lyric.isEmpty) {
            return Center(
              child: Text('没有找到歌词',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            );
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
            padding: const EdgeInsets.symmetric(horizontal: 6),
            itemCount: lyric.lines.length,
            itemBuilder: (context, index) {
              final isActive = index == active;
              return SizedBox(
                height: 44,
                child: Center(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(
                      fontSize: isActive ? 17 : 14,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                      color: isActive
                          ? scheme.primary
                          : scheme.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                    child: Text(
                      lyric.lines[index].text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
