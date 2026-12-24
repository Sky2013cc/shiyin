import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/source/source_api.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../auth/login_page.dart';
import '../downloads/downloads_page.dart';
import '../effects/effects_page.dart';
import '../history/recent_tracks_page.dart';
import '../settings/settings_page.dart';
import 'favorite_tracks_page.dart';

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
  }

  void _reload() {
    _foldersFuture = ref.read(biliSourceProvider).favoriteFolders();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final session = ref.watch(sessionControllerProvider);
    final scheme = Theme.of(context).colorScheme;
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
            Glass(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [scheme.primary, scheme.tertiary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: Icon(Icons.person_rounded, size: 28, color: scheme.onPrimary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('已登录', style: TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          'UID ${session.dedeUserId}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref.read(sessionControllerProvider.notifier).logout();
                      if (mounted) setState(_reload);
                    },
                    child: const Text('退出'),
                  ),
                ],
              ),
            ),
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
                        const Text('我的下载', style: TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          '离线缓存，仅供个人使用',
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
