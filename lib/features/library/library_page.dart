import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/source/source_api.dart';
import '../../state/providers.dart';
import '../auth/login_page.dart';
import '../downloads/downloads_page.dart';
import 'favorite_tracks_page.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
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
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    ref.listen(sessionControllerProvider, (previous, next) {
      if (previous?.isLoggedIn != next.isLoggedIn) {
        setState(_reload);
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的'),
        actions: [
          if (session.isLoggedIn)
            IconButton(
              tooltip: '退出登录',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await ref.read(sessionControllerProvider.notifier).logout();
                if (mounted) setState(_reload);
              },
            ),
        ],
      ),
      body: !session.isLoggedIn
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.account_circle_outlined, size: 72),
                    const SizedBox(height: 12),
                    const Text('登录后同步你的 B 站收藏夹'),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      icon: const Icon(Icons.qr_code),
                      label: const Text('扫码登录'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const LoginPage(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                ListTile(
                  leading: const Icon(Icons.download_for_offline_outlined),
                  title: const Text('我的下载'),
                  subtitle: const Text('离线缓存，仅供个人使用'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DownloadsPage(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'B 站收藏夹',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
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
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Text('收藏夹加载失败：${snapshot.error}'),
                            const SizedBox(height: 8),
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
                          ListTile(
                            leading: const Icon(Icons.folder_special_outlined),
                            title: Text(folder.title),
                            subtitle: Text('${folder.count} 首'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      FavoriteTracksPage(folder: folder),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
    );
  }
}
