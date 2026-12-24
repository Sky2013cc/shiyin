import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/stream_info.dart';
import '../core/models/track.dart';
import '../core/source/source_api.dart';
import '../features/library/playlist_controller.dart';
import '../state/player_controller.dart';
import '../state/providers.dart';
import 'glass.dart';

String _fmtBandwidth(int bps) {
  final mbPerMin = bps / 8 / 1024 / 1024 * 60;
  if (mbPerMin < 0.05) return '<0.1 MB/分钟';
  return '${mbPerMin.toStringAsFixed(1)} MB/分钟';
}

/// 长按/点击“更多”时弹出的曲目操作面板。
Future<void> showTrackActions(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final scheme = Theme.of(context).colorScheme;
  final isLocal = track.localPath != null;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Glass(
            borderRadius: 32,
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                      if (track.artist.isNotEmpty)
                        Text(track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                )),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                _actionTile(context, Icons.play_arrow_rounded, '立即播放', () async {
                  Navigator.of(sheetContext).pop();
                  await ref.read(playerControllerProvider.notifier).playSingle(track);
                }),
                _actionTile(context, Icons.queue_play_next_rounded, '下一首播放', () {
                  Navigator.of(sheetContext).pop();
                  ref.read(playerControllerProvider.notifier).playNext(track);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已加入下一首播放')),
                  );
                }),
                _actionTile(context, Icons.playlist_add_rounded, '添加到播放列表', () {
                  Navigator.of(sheetContext).pop();
                  showAddToPlaylistSheet(context, ref, track);
                }),
                _actionTile(context, Icons.favorite_border_rounded, '添加到 B 站收藏夹', () {
                  Navigator.of(sheetContext).pop();
                  showAddToFavoriteSheet(context, ref, track);
                }),
                if (!isLocal)
                  _actionTile(context, Icons.download_rounded, '下载音频（选择音质）', () {
                    Navigator.of(sheetContext).pop();
                    showDownloadQualitySheet(context, ref, track);
                  }),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _actionTile(
  BuildContext context,
  IconData icon,
  String label,
  VoidCallback onTap,
) {
  final scheme = Theme.of(context).colorScheme;
  return ListTile(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    leading: Icon(icon, color: scheme.primary),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    onTap: onTap,
  );
}

/// 选择本地歌单添加（可现场新建）。
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final scheme = Theme.of(context).colorScheme;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return Consumer(
        builder: (sheetContext, sheetRef, _) {
          final playlists = sheetRef.watch(playlistControllerProvider);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Glass(
                borderRadius: 32,
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('添加到播放列表',
                          style: Theme.of(sheetContext).textTheme.titleLarge),
                    ),
                    const SizedBox(height: 8),
                    if (playlists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                        child: Text('还没有本地歌单，先新建一个吧',
                            style: TextStyle(color: scheme.onSurfaceVariant)),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 300),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final playlist in playlists)
                              ListTile(
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18)),
                                leading: Icon(
                                  sheetRef.read(playlistControllerProvider.notifier)
                                          .contains(playlist.id, track.id)
                                      ? Icons.check_circle_rounded
                                      : Icons.playlist_play_rounded,
                                  color: scheme.primary,
                                ),
                                title: Text(playlist.name,
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('${playlist.tracks.length} 首',
                                    style: TextStyle(color: scheme.onSurfaceVariant)),
                                onTap: () async {
                                  Navigator.of(sheetContext).pop();
                                  final added = await ref
                                      .read(playlistControllerProvider.notifier)
                                      .addTrack(playlist.id, track);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                        content: Text(added
                                            ? '已添加到「${playlist.name}」'
                                            : '「${playlist.name}」里已经有这首歌了')));
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('新建歌单并添加'),
                      onPressed: () async {
                        Navigator.of(sheetContext).pop();
                        final name = await promptText(context,
                            title: '新建歌单', hint: '输入歌单名称', initial: '我的歌单');
                        if (name == null || name.trim().isEmpty) return;
                        final playlist = await ref
                            .read(playlistControllerProvider.notifier)
                            .create(name);
                        await ref
                            .read(playlistControllerProvider.notifier)
                            .addTrack(playlist.id, track);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('已添加到「${playlist.name}」')));
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

/// 选择要加入的 B 站收藏夹。
Future<void> showAddToFavoriteSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final scheme = Theme.of(context).colorScheme;
  final session = ref.read(sessionControllerProvider);
  if (!session.isLoggedIn) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('请先在「我的」里扫码登录 B 站账号')),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Glass(
            borderRadius: 32,
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
            child: FutureBuilder<List<FavoriteFolder>>(
              future: ref.read(biliSourceProvider).favoriteFolders(),
              builder: (context, snapshot) {
                Widget child;
                if (snapshot.connectionState == ConnectionState.waiting) {
                  child = const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  );
                } else if (snapshot.hasError) {
                  child = Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text('收藏夹加载失败：${snapshot.error}',
                        style: TextStyle(color: scheme.error)),
                  );
                } else {
                  final folders = snapshot.data ?? const <FavoriteFolder>[];
                  if (folders.isEmpty) {
                    child = const Padding(
                      padding: EdgeInsets.all(18),
                      child: Text('没有可用的收藏夹，请先在 B 站创建收藏夹'),
                    );
                  } else {
                    child = ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 360),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final folder in folders)
                            ListTile(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18)),
                              leading: Icon(Icons.folder_special_rounded,
                                  color: scheme.primary),
                              title: Text(folder.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('${folder.count} 首',
                                  style: TextStyle(color: scheme.onSurfaceVariant)),
                              onTap: () async {
                                Navigator.of(sheetContext).pop();
                                try {
                                  await ref
                                      .read(biliSourceProvider)
                                      .addToFavorite(track, folder.id);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('已加入收藏夹「${folder.title}」')));
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('加入收藏夹失败：$e')));
                                  }
                                }
                              },
                            ),
                        ],
                      ),
                    );
                  }
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      child: Text('添加到 B 站收藏夹',
                          style: Theme.of(sheetContext).textTheme.titleLarge),
                    ),
                    child,
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

/// 下载前选择音质：只列 DASH 音频流（不下载视频，省流量）。
Future<void> showDownloadQualitySheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final scheme = Theme.of(context).colorScheme;
  final source = ref.read(primarySourceProvider);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Glass(
            borderRadius: 32,
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
            child: FutureBuilder<List<StreamInfo>>(
              future: source.availableStreams(track),
              builder: (context, snapshot) {
                Widget child;
                if (snapshot.connectionState == ConnectionState.waiting) {
                  child = const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  );
                } else if (snapshot.hasError || (snapshot.data?.isEmpty ?? true)) {
                  child = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('获取音质列表失败：${snapshot.error ?? '没有可用音频'}',
                            style: TextStyle(color: scheme.error)),
                      ),
                      FilledButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          ref.read(downloadControllerProvider.notifier).downloadTrack(track);
                        },
                        child: const Text('仍然按默认音质下载'),
                      ),
                    ],
                  );
                } else {
                  final streams = snapshot.data!;
                  child = ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final s in streams)
                          ListTile(
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18)),
                            leading: Icon(
                              s.extension == '.flac'
                                  ? Icons.hd_rounded
                                  : Icons.audiotrack_rounded,
                              color: scheme.primary,
                            ),
                            title: Text(
                              '${s.qualityLabel} · ${s.extension.replaceFirst('.', '').toUpperCase()}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${_fmtBandwidth(s.bandwidth)} · 仅音频',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              ref.read(downloadControllerProvider.notifier).downloadTrack(
                                    track,
                                    quality: 'id:${s.qualityId}',
                                  );
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                  content: Text('已加入下载队列（${s.qualityLabel}，仅音频）')));
                            },
                          ),
                      ],
                    ),
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('选择下载音质',
                          style: Theme.of(sheetContext).textTheme.titleLarge),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Text('只下载音频流（DASH audio），不含视频轨，更省流量',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              )),
                    ),
                    child,
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

/// 通用单行输入对话框。取消返回 null。
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? hint,
  String initial = '',
  String confirmLabel = '确定',
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}
