import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import 'playlist_controller.dart';
import 'playlist_detail_page.dart';

/// 本地歌单列表：新建、重命名、删除、进入。
class PlaylistsPage extends ConsumerStatefulWidget {
  const PlaylistsPage({super.key});

  @override
  ConsumerState<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends ConsumerState<PlaylistsPage> {
  @override
  void initState() {
    super.initState();
    ref.read(playlistControllerProvider.notifier).restore();
  }

  Future<void> _create() async {
    final name = await promptText(context,
        title: '新建歌单', hint: '输入歌单名称', initial: '我的歌单');
    if (name == null || name.trim().isEmpty) return;
    await ref.read(playlistControllerProvider.notifier).create(name);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playlists = ref.watch(playlistControllerProvider);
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
                        child: Text('我的歌单',
                            style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.icon(
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('新建'),
                        onPressed: _create,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: playlists.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.playlist_add_rounded,
                                  size: 56, color: scheme.onSurfaceVariant),
                              const SizedBox(height: 10),
                              Text('还没有本地歌单',
                                  style: TextStyle(color: scheme.onSurfaceVariant)),
                              const SizedBox(height: 14),
                              FilledButton(onPressed: _create, child: const Text('新建歌单')),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                          itemCount: playlists.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final playlist = playlists[index];
                            return Glass(
                              borderRadius: 24,
                              padding: const EdgeInsets.all(12),
                              onTap: () {
                                Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => PlaylistDetailPage(
                                      playlistId: playlist.id),
                                ));
                              },
                              child: Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      color: scheme.primaryContainer,
                                    ),
                                    child: Icon(Icons.queue_music_rounded,
                                        color: scheme.onPrimaryContainer),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(playlist.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800)),
                                        const SizedBox(height: 2),
                                        Text('${playlist.tracks.length} 首',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                    color: scheme.onSurfaceVariant)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '重命名',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () async {
                                      final name = await promptText(context,
                                          title: '重命名歌单',
                                          initial: playlist.name);
                                      if (name == null || name.trim().isEmpty) return;
                                      await ref
                                          .read(playlistControllerProvider.notifier)
                                          .rename(playlist.id, name);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: '删除',
                                    icon: const Icon(Icons.delete_outline_rounded),
                                    onPressed: () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (dialogContext) => AlertDialog(
                                          title: const Text('删除歌单'),
                                          content: Text(
                                              '确定删除「${playlist.name}」？歌曲文件不会被删除。'),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.of(dialogContext).pop(false),
                                              child: const Text('取消'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.of(dialogContext).pop(true),
                                              child: const Text('删除'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok == true) {
                                        await ref
                                            .read(playlistControllerProvider.notifier)
                                            .delete(playlist.id);
                                      }
                                    },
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
