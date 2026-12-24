import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';

class RecentTracksPage extends ConsumerWidget {
  const RecentTracksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(historyControllerProvider);
    final scheme = Theme.of(context).colorScheme;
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
                        onTap: () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('最近播放', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      if (tracks.isNotEmpty)
                        TextButton(
                          onPressed: () =>
                              ref.read(historyControllerProvider.notifier).clear(),
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: tracks.isEmpty
                      ? Center(
                          child: Text('还没有播放记录',
                              style: TextStyle(color: scheme.onSurfaceVariant)),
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
                              onLongPress: () => showTrackActions(context, ref, track),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: track.coverUrl == null
                                        ? Container(
                                            width: 52,
                                            height: 52,
                                            color: scheme.primaryContainer,
                                            child: Icon(Icons.music_note,
                                                color: scheme.onPrimaryContainer),
                                          )
                                        : Image.network(
                                            track.coverUrl!,
                                            width: 52,
                                            height: 52,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => Container(
                                              width: 52,
                                              height: 52,
                                              color: scheme.primaryContainer,
                                              child: Icon(Icons.music_note,
                                                  color: scheme.onPrimaryContainer),
                                            ),
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(track.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 4),
                                        Text(
                                          track.pageTitle == null || track.pageTitle!.isEmpty
                                              ? (track.artist.isEmpty ? '未知歌手' : track.artist)
                                              : '${track.artist.isEmpty ? '未知歌手' : track.artist} · ${track.pageTitle}',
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
}
