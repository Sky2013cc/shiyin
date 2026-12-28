import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import '../ai/ai_gate.dart';
import 'download_controller.dart';

class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage> {
  bool _aiWorking = false;

  Future<void> _aiPurifyAll() async {
    final ok = await ensureAiReady(context, ref);
    if (!ok || !mounted) return;
    final controller = ref.read(downloadControllerProvider.notifier);
    final done = ref
        .read(downloadControllerProvider)
        .where((t) => t.status == DownloadStatus.done && t.filePath != null)
        .toList();
    if (done.isEmpty) return;
    setState(() => _aiWorking = true);
    var success = 0;
    String? lastError;
    for (final task in done) {
      try {
        await controller.purifyWithAi(task.track.id);
        success++;
      } catch (e) {
        lastError = e.toString();
      }
    }
    if (!mounted) return;
    setState(() => _aiWorking = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(lastError == null
          ? 'AI 净化完成，处理 $success 首'
          : 'AI 净化处理 $success 首，部分失败：$lastError'),
    ));
  }

  Future<void> _rename(BuildContext context, DownloadTask task) async {
    final initial = task.track.artist.isEmpty
        ? task.track.title
        : '${task.track.title} - ${task.track.artist}';
    final name = await promptText(
      context,
      title: '重命名',
      hint: '歌名 - 歌手（歌手可留空）',
      initial: initial,
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(downloadControllerProvider.notifier).renameTask(task.track.id, name);
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(downloadControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final doneTracks = <Track>[
      for (final t in tasks)
        if (t.status == DownloadStatus.done && t.filePath != null)
          t.track.copyWith(localPath: t.filePath),
    ];
    final hasDone = doneTracks.isNotEmpty;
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
                            Text('本地歌单 · 我的下载',
                                style: Theme.of(context).textTheme.titleLarge),
                            Text(
                              '仅下载音频，仅供个人离线缓存',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      if (hasDone)
                        IconButton(
                          tooltip: '播放全部',
                          icon: Icon(Icons.play_circle_fill_rounded, color: scheme.primary),
                          onPressed: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .playTracks(doneTracks, 0);
                            Navigator.of(context).pop();
                          },
                        ),
                      if (hasDone)
                        IconButton(
                          tooltip: 'AI 净化全部（重命名）',
                          icon: _aiWorking
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.auto_fix_high_rounded),
                          onPressed: _aiWorking ? null : _aiPurifyAll,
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
                              onLongPress: () => showTrackActions(context, ref, track),
                              child: Row(
                                children: [
                                  _cover(context, task),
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
                                  _actions(context, ref, task, isDone),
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

  Widget _cover(BuildContext context, DownloadTask task) {
    final track = task.track;
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: 52,
      height: 52,
      color: scheme.primaryContainer,
      child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
    );
    Widget networkOrFallback() {
      if (track.coverUrl == null) return fallback;
      return Image.network(
        track.coverUrl!,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      );
    }

    // 优先本地封面（离线可用）：extra 里的 meta 路径，重启后 extra
    // 可能丢失，再退到音频同名 .jpg。本地文件不存在时 errorBuilder
    // 自动落到网络图，不需要在 build 里做同步文件检查。
    final localCover = track.extra['localCover'];
    final filePath = task.filePath;
    final siblingCover =
        filePath?.replaceFirst(RegExp(r'\.[^./\\]+$'), '.jpg');
    final localPath =
        (localCover != null && localCover.isNotEmpty) ? localCover : siblingCover;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: localPath == null
          ? networkOrFallback()
          : Image.file(
              File(localPath),
              width: 52,
              height: 52,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => networkOrFallback(),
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
        return Text('已暂停 · $pct%',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ));
      case DownloadStatus.done:
        final parts = <String>[
          task.track.artist.isEmpty ? '未知歌手' : task.track.artist,
          if (task.format.isNotEmpty) task.format,
          if (task.qualityLabel.isNotEmpty) task.qualityLabel,
        ];
        return Text(parts.join(' · '),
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

  Widget _actions(BuildContext context, WidgetRef ref, DownloadTask task, bool isDone) {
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
            tooltip: (task.status == DownloadStatus.downloading ||
                    task.status == DownloadStatus.queued)
                ? '暂停'
                : '继续',
            icon: Icon(
              (task.status == DownloadStatus.downloading ||
                      task.status == DownloadStatus.queued)
                  ? Icons.pause_circle_outline_rounded
                  : Icons.play_circle_outline_rounded,
            ),
            onPressed: () => controller.togglePause(task.track.id),
          ),
        if (isDone)
          PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (value) async {
              switch (value) {
                case 'rename':
                  await _rename(context, task);
                case 'rules':
                  await controller.purifyWithRules(task.track.id);
                case 'ai':
                  final ok = await ensureAiReady(context, ref);
                  if (!ok || !context.mounted) return;
                  try {
                    await controller.purifyWithAi(task.track.id);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('AI 净化完成')),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('AI 净化失败：$e')),
                      );
                    }
                  }
                case 'next':
                  ref.read(playerControllerProvider.notifier).playNext(task.track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已加入下一首播放')),
                  );
                case 'playlist':
                  showAddToPlaylistSheet(context, ref, task.track);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('重命名')),
              PopupMenuItem(value: 'rules', child: Text('自动净化（按标题提取）')),
              PopupMenuItem(value: 'ai', child: Text('AI 净化（重命名）')),
              PopupMenuItem(value: 'next', child: Text('下一首播放')),
              PopupMenuItem(value: 'playlist', child: Text('添加到播放列表')),
            ],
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
