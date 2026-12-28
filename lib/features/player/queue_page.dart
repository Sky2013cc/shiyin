import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';

/// 当前播放列表（播放队列）。
class QueuePage extends ConsumerWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final queue = state.queue;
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
                            Text('播放列表',
                                style: Theme.of(context).textTheme.titleLarge),
                            Text(
                                queue.isEmpty
                                    ? '0 首'
                                    : '${queue.length} 首 · 正在播放第 ${state.index + 1} 首',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    )),
                          ],
                        ),
                      ),
                      if (queue.isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            await controller.clearQueue();
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          child: const Text('清空'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: queue.isEmpty
                      ? Center(
                          child: Text('播放列表是空的',
                              style: TextStyle(color: scheme.onSurfaceVariant)),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                          itemCount: queue.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final track = queue[index];
                            final current = index == state.index;
                            return Glass(
                              borderRadius: 22,
                              padding: const EdgeInsets.all(10),
                              onTap: () => controller.playAt(index),
                              child: Row(
                                children: [
                                  _cover(context, track, current),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          track.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: current ? scheme.primary : null,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          track.artist.isEmpty ? '未知歌手' : track.artist,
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
                                  if (current)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Icon(Icons.graphic_eq_rounded,
                                          color: scheme.primary, size: 20),
                                    ),
                                  IconButton(
                                    tooltip: '更多',
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onPressed: () => showTrackActions(context, ref, track),
                                  ),
                                  if (!current)
                                    IconButton(
                                      tooltip: '移出队列',
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () => controller.removeFromQueue(index),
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

  Widget _cover(BuildContext context, Track track, bool current) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 46,
      height: 46,
      color: scheme.primaryContainer,
      child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
    );
    final cover = track.coverUrl == null
        ? fallback
        : Image.network(track.coverUrl!,
            width: 46,
            height: 46,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => fallback);
    return ClipRRect(borderRadius: BorderRadius.circular(14), child: cover);
  }
}
