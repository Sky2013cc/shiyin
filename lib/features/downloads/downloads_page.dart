import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import 'download_controller.dart';

class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(downloadControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final doneTracks = <Track>[
      for (final t in tasks)
        if (t.status == DownloadStatus.done && t.filePath != null)
          t.track.copyWith(localPath: t.filePath),
    ];
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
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
                            Text('我的下载', style: Theme.of(context).textTheme.titleLarge),
                            Text(
                              '仅供个人离线缓存，请勿传播',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: tasks.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.download_done_rounded,
                                  size: 56, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 10),
                              Text('还没有下载的内容',
                                  style: TextStyle(color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                          itemCount: tasks.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final task = tasks[index];
                            final track = task.track;
                            final isDone = task.status == DownloadStatus.done &&
                                task.filePath != null;
                            return Glass(
                              borderRadius: 24,
                              padding: const EdgeInsets.all(10),
                              onTap: isDone
                                  ? () {
                                      final playIndex = doneTracks
                                          .indexWhere((t) => t.id == track.id);
                                      if (playIndex >= 0) {
                                        ref
                                            .read(playerControllerProvider.notifier)
                                            .playTracks(doneTracks, playIndex);
                                        Navigator.of(context).pop();
                                      }
                                    }
                                  : null,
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
                                            style: const TextStyle(fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 4),
                                        _subtitle(context, task),
                                      ],
                                    ),
                                  ),
                                  _actions(context, ref, task),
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

  Widget _subtitle(BuildContext context, DownloadTask task) {
    final scheme = Theme.of(context).colorScheme;
    switch (task.status) {
      case DownloadStatus.queued:
        return Text('等待中',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ));
      case DownloadStatus.downloading:
        final totalMb = task.totalBytes > 0
            ? '${(task.totalBytes / 1024 / 1024).toStringAsFixed(1)}MB'
            : '未知大小';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: task.progress, minHeight: 5),
            ),
            const SizedBox(height: 4),
            Text('${(task.progress * 100).toStringAsFixed(0)}% / $totalMb',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    )),
          ],
        );
      case DownloadStatus.paused:
        final pct = (task.progress * 100).toStringAsFixed(0);
        return Text('已暂停 · ' + pct + '%',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ));
      case DownloadStatus.done:
        final label = task.format.isEmpty
            ? task.track.artist
            : '${task.track.artist} · ${task.format}';
        return Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ));
      case DownloadStatus.failed:
        return Text(
          task.error ?? '下载失败',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: scheme.error),
        );
    }
  }

  Widget _actions(BuildContext context, WidgetRef ref, DownloadTask task) {
    final controller = ref.read(downloadControllerProvider.notifier);
    final canToggle = task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed ||
        task.status == DownloadStatus.queued;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (canToggle)
          IconButton(
            tooltip: task.status == DownloadStatus.downloading ? '暂停' : '继续',
            icon: Icon(
              task.status == DownloadStatus.downloading
                  ? Icons.pause_circle_outline_rounded
                  : Icons.play_circle_outline_rounded,
            ),
            onPressed: () => controller.togglePause(task.track.id),
          ),
        IconButton(
          tooltip: '删除',
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () => controller.deleteTask(task.track.id),
        ),
      ],
    );
  }
}
