import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import 'download_controller.dart';

class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(downloadControllerProvider);
    if (tasks.isEmpty) {
      return const Scaffold(
        appBar: _DownloadsAppBar(),
        body: Center(child: Text('还没有下载的内容')),
      );
    }
    final doneTracks = <Track>[
      for (final t in tasks)
        if (t.status == DownloadStatus.done && t.filePath != null)
          t.track.copyWith(localPath: t.filePath),
    ];
    return Scaffold(
      appBar: const _DownloadsAppBar(),
      body: ListView.separated(
        itemCount: tasks.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final task = tasks[index];
          final track = task.track;
          final isDone = task.status == DownloadStatus.done && task.filePath != null;
          return ListTile(
            leading: _cover(context, track),
            title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: _subtitle(context, task),
            trailing: _trailingIcon(task),
            onTap: isDone
                ? () {
                    final playIndex = doneTracks.indexWhere((t) => t.id == track.id);
                    if (playIndex >= 0) {
                      ref
                          .read(playerControllerProvider.notifier)
                          .playTracks(doneTracks, playIndex);
                      Navigator.of(context).pop();
                    }
                  }
                : null,
          );
        },
      ),
    );
  }

  Widget _cover(BuildContext context, Track track) {
    if (track.coverUrl == null) {
      return const CircleAvatar(child: Icon(Icons.music_note));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.network(
        track.coverUrl!,
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            const CircleAvatar(child: Icon(Icons.music_note)),
      ),
    );
  }

  Widget _subtitle(BuildContext context, DownloadTask task) {
    switch (task.status) {
      case DownloadStatus.queued:
        return const Text('等待中');
      case DownloadStatus.downloading:
        final totalMb = task.totalBytes > 0
            ? '${(task.totalBytes / 1024 / 1024).toStringAsFixed(1)}MB'
            : '未知大小';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: task.progress),
            const SizedBox(height: 4),
            Text('${(task.progress * 100).toStringAsFixed(0)}% / $totalMb'),
          ],
        );
      case DownloadStatus.done:
        return Text(task.track.artist, maxLines: 1, overflow: TextOverflow.ellipsis);
      case DownloadStatus.failed:
        return Text(
          task.error ?? '下载失败',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        );
    }
  }

  Widget? _trailingIcon(DownloadTask task) {
    switch (task.status) {
      case DownloadStatus.queued:
        return const Icon(Icons.hourglass_empty);
      case DownloadStatus.downloading:
        return const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case DownloadStatus.done:
        return const Icon(Icons.play_circle_outline);
      case DownloadStatus.failed:
        return const Icon(Icons.error_outline);
    }
  }
}

class _DownloadsAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _DownloadsAppBar();
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('我的下载'),
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(22),
        child: Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: Text(
            '仅供个人离线缓存，请勿传播',
            style: TextStyle(fontSize: 11),
          ),
        ),
      ),
    );
  }
}
