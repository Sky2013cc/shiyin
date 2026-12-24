import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import 'playlist_controller.dart';

class PlaylistDetailPage extends ConsumerWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});

  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final all = ref.watch(playlistControllerProvider);
    final matches = all.where((p) => p.id == playlistId).toList();
    final playlist = matches.isEmpty ? null : matches.first;
    if (playlist == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            const Positioned.fill(child: AmbientBackground()),
            SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('歌单不存在或已删除'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    final tracks = playlist.tracks;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      Glass(
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        onTap: () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(playlist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge),
                            Text('${tracks.length} 首 · 本地歌单',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    )),
                          ],
                        ),
                      ),
                      if (tracks.isNotEmpty)
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: const Text('全部播放'),
                          onPressed: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .playTracks(tracks, 0);
                          },
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: tracks.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.music_note_rounded,
                                  size: 56, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 10),
                              Text('歌单还是空的，长按任意歌曲「添加到播放列表」',
                                  style: TextStyle(color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                          itemCount: tracks.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final track = tracks[index];
                            return Glass(
                              borderRadius: 24,
                              padding: const EdgeInsets.all(10),
                              onTap: () {
                                ref
                                    .read(playerControllerProvider.notifier)
                                    .playTracks(tracks, index);
                              },
                              child: Row(
                                children: [
                                  _cover(context, track),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(track.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 4),
                                        Text(
                                          track.artist.isEmpty
                                              ? '未知歌手'
                                              : track.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(color: scheme.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '更多',
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onPressed: () => showTrackActions(context, ref, track),
                                  ),
                                  IconButton(
                                    tooltip: '移出歌单',
                                    icon: const Icon(Icons.remove_circle_outline_rounded),
                                    onPressed: () => ref
                                        .read(playlistControllerProvider.notifier)
                                        .removeTrack(playlist.id, track.id),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(BuildContext context, Track track) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 52,
      height: 52,
      color: scheme.primaryContainer,
      child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
    );
    if (track.coverUrl == null) {
      return ClipRRect(borderRadius: BorderRadius.circular(16), child: fallback);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.network(
        track.coverUrl!,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
