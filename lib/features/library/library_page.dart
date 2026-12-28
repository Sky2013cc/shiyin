import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/source/source_api.dart';
import '../../state/providers.dart';
import '../../source/bilibili/bili_user.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import '../auth/login_page.dart';
import '../downloads/downloads_page.dart';
import '../effects/effects_page.dart';
import '../history/recent_tracks_page.dart';
import '../settings/settings_page.dart';
import 'favorite_tracks_page.dart';
import 'playlist_controller.dart';
import 'playlist_detail_page.dart';
import 'playlists_page.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> with AutomaticKeepAliveClientMixin<LibraryPage> {
  Future<List<FavoriteFolder>>? _foldersFuture;

  @override
  void initState() {
    super.initState();
    _reload();
    ref.read(playlistControllerProvider.notifier).restore();
  }

  void _reload() {
    _foldersFuture = ref.read(biliSourceProvider).favoriteFolders();
  }

  @override
  bool get wantKeepAlive => true;

  Future<void> _createPlaylist() async {
    final name = await promptText(context,
        title: '新建歌单', hint: '输入歌单名称', initial: '我的歌单');
    if (name == null || name.trim().isEmpty) return;
    await ref.read(playlistControllerProvider.notifier).create(name);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final session = ref.watch(sessionControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final playlists = ref.watch(playlistControllerProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (previous?.isLoggedIn != next.isLoggedIn) {
        setState(_reload);
      }
    });
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 180),
        children: [
          Row(
            children: [
              Expanded(
                child: Text('我的', style: Theme.of(context).textTheme.headlineLarge),
              ),
              Glass(
                width: 44,
                height: 44,
                borderRadius: 22,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const EffectsPage()),
                  );
                },
                child: const Icon(Icons.tune_rounded, size: 22),
              ),
              const SizedBox(width: 8),
              Glass(
                width: 44,
                height: 44,
                borderRadius: 22,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
                  );
                },
                child: const Icon(Icons.settings_rounded, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Glass(
            borderRadius: 24,
            padding: const EdgeInsets.all(14),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const RecentTracksPage()),
              );
            },
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: scheme.tertiaryContainer,
                  ),
                  child: Icon(Icons.history_rounded, color: scheme.onTertiaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('最近播放', style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text('自动记录最近听过的歌',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              )),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (!session.isLoggedIn)
            Glass(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [scheme.primary, scheme.tertiary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Icon(Icons.person_rounded, size: 40, color: scheme.onPrimary),
                  ),
                  const SizedBox(height: 14),
                  Text('登录后同步你的 B 站收藏夹', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(Icons.qr_code_rounded),
                    label: const Text('扫码登录'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const LoginPage()),
                      );
                    },
                  ),
                ],
              ),
            )
          else ...[
            _AccountCard(sessionUid: session.dedeUserId),
          ],
          const SizedBox(height: 10),
          Glass(
            borderRadius: 24,
            padding: const EdgeInsets.all(14),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DownloadsPage()),
              );
            },
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: scheme.primaryContainer,
                  ),
                  child: Icon(Icons.download_for_offline_rounded,
                      color: scheme.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('本地歌单 · 我的下载', style: TextStyle(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                        '已下载的音频，离线可播',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Text('我的歌单', style: Theme.of(context).textTheme.titleLarge),
              ),
              TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建'),
                onPressed: _createPlaylist,
              ),
              if (playlists.isNotEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const PlaylistsPage(),
                    ));
                  },
                  child: const Text('全部'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (playlists.isEmpty)
            Glass(
              borderRadius: 24,
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Icon(Icons.playlist_add_rounded, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('长按任意歌曲「添加到播放列表」，或点右上角新建',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            )),
                  ),
                ],
              ),
            )
          else
            for (final playlist in playlists.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Glass(
                  borderRadius: 24,
                  padding: const EdgeInsets.all(12),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => PlaylistDetailPage(playlistId: playlist.id),
                    ));
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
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
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text('${playlist.tracks.length} 首',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    )),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
          if (session.isLoggedIn) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('B 站收藏夹', style: Theme.of(context).textTheme.titleLarge),
            ),
            FutureBuilder<List<FavoriteFolder>>(
              future: _foldersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Glass(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text('收藏夹加载失败：${snapshot.error}'),
                        TextButton(
                          onPressed: () => setState(_reload),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  );
                }
                final folders = snapshot.data ?? const <FavoriteFolder>[];
                if (folders.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('没有找到收藏夹')),
                  );
                }
                return Column(
                  children: [
                    for (final folder in folders)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Glass(
                          borderRadius: 24,
                          padding: const EdgeInsets.all(12),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => FavoriteTracksPage(folder: folder),
                              ),
                            );
                          },
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  color: scheme.secondaryContainer,
                                ),
                                child: Icon(Icons.folder_special_rounded,
                                    color: scheme.onSecondaryContainer),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(folder.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 2),
                                    Text('${folder.count} 首',
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            )),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '一键播放',
                                icon: Icon(Icons.play_circle_filled_rounded,
                                    color: scheme.primary),
                                onPressed: () {
                                  if (folder.count == 0) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('收藏夹是空的')),
                                    );
                                    return;
                                  }
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => FavoriteTracksPage(
                                          folder: folder, autoplay: true),
                                    ),
                                  );
                                },
                              ),
                              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _AccountCard extends ConsumerWidget {
  const _AccountCard({required this.sessionUid});

  final String sessionUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final infoAsync = ref.watch(biliUserInfoProvider);
    final info = infoAsync.valueOrNull;
    final name = (info?.name.isNotEmpty ?? false) ? info!.name : '已登录';
    final face = info?.face ?? '';
    return Glass(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primaryContainer,
            ),
            clipBehavior: Clip.antiAlias,
            child: face.isEmpty
                ? Icon(Icons.person_rounded, size: 30, color: scheme.onPrimaryContainer)
                : Image.network(
                    face,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(Icons.person_rounded,
                        size: 30, color: scheme.onPrimaryContainer),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (info != null) ...[
                      const SizedBox(width: 6),
                      _VipBadge(info: info),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  info == null
                      ? 'UID $sessionUid${infoAsync.isLoading ? ' · 加载资料中…' : ''}'
                      : 'UID ${info.mid == 0 ? sessionUid : info.mid} · Lv${info.level}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          if (infoAsync.hasError)
            IconButton(
              tooltip: '重新加载账号资料',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => ref.invalidate(biliUserInfoProvider),
            ),
          TextButton(
            onPressed: () async {
              final notifier =
                  ref.read(sessionControllerProvider.notifier);
              final ok = await notifier.logout();
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      notifier.lastPersistenceError ??
                          '退出登录失败：本地凭据未清除，重启后可能恢复登录',
                    ),
                  ),
                );
              }
            },
            child: const Text('退出'),
          ),
        ],
      ),
    );
  }
}

class _VipBadge extends StatelessWidget {
  const _VipBadge({required this.info});

  final BiliUserInfo info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final vip = info.isVip;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: vip ? const Color(0xFFFFE9C2) : scheme.surfaceContainerHighest,
        border: Border.all(
          color: vip ? const Color(0xFFE0A552) : scheme.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            vip ? Icons.workspace_premium_rounded : Icons.cancel_outlined,
            size: 13,
            color: vip ? const Color(0xFF8A5A12) : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
          Text(
            info.vipLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: vip ? const Color(0xFF8A5A12) : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
