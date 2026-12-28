import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import '../ai/mood_dj_page.dart';

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> with AutomaticKeepAliveClientMixin<DiscoverPage> {
  /// 首页分区内存缓存（静态，页面重建也保留），TTL 5 分钟。
  static List<HomeSection>? _cache;
  static DateTime? _cacheAt;
  static const _cacheTtl = Duration(minutes: 5);

  late Future<List<HomeSection>> _future;

  /// 最近一次刷新失败、正在显示缓存内容。
  bool _showingStaleCache = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  bool get _cacheFresh {
    final at = _cacheAt;
    return _cache != null &&
        at != null &&
        DateTime.now().difference(at) < _cacheTtl;
  }

  /// 默认优先用未过期缓存；[force] 时（下拉刷新/点刷新）强制拉新数据。
  /// 拉取失败时有缓存先用缓存并置 [_showingStaleCache] 提示，
  /// 无缓存才把错误抛给 FutureBuilder 显示错误页。
  void _reload({bool force = false}) {
    if (!force && _cacheFresh) {
      _showingStaleCache = false;
      _future = Future.value(_cache);
      return;
    }
    _future = () async {
      try {
        final sections =
            await ref.read(biliSourceProvider).homeSections();
        _cache = sections;
        _cacheAt = DateTime.now();
        _showingStaleCache = false;
        return sections;
      } catch (_) {
        final cached = _cache;
        if (cached != null) {
          _showingStaleCache = true;
          return cached;
        }
        rethrow;
      }
    }();
  }

  Future<void> _refresh() async {
    setState(() => _reload(force: true));
    await _future;
    if (mounted) setState(() {});
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: FutureBuilder<List<HomeSection>>(
        future: _future,
        builder: (context, snapshot) {
          // 刷新等待期间继续显示缓存，避免内容闪空。
          final sections =
              snapshot.data ?? _cache ?? const <HomeSection>[];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 180),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('发现', style: Theme.of(context).textTheme.headlineLarge),
                          const SizedBox(height: 4),
                          Text(
                            '从 B 站音乐区发现好听的',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: '刷新',
                      child: Semantics(
                        button: true,
                        label: '刷新',
                        onTap: () => setState(() => _reload(force: true)),
                        child: Glass(
                          width: 46,
                          height: 46,
                          borderRadius: 23,
                          onTap: () =>
                              setState(() => _reload(force: true)),
                          child: const ExcludeSemantics(
                            child: Icon(Icons.refresh_rounded, size: 22),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Glass(
                  borderRadius: 26,
                  padding: const EdgeInsets.all(16),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const MoodDjPage()),
                    );
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: scheme.primaryContainer,
                        ),
                        child: Icon(Icons.mood_rounded, color: scheme.onPrimaryContainer),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('情绪音乐师', style: TextStyle(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(
                              '按此刻的心情，AI 从 B 站音乐里为你挑一组歌',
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
                if (_showingStaleCache) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.cloud_off_rounded,
                          size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                      Text(
                        '刷新失败，正在显示缓存内容',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                if (snapshot.connectionState == ConnectionState.waiting &&
                    sections.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 120),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (snapshot.hasError)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Glass(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(Icons.cloud_off_rounded, size: 44),
                          const SizedBox(height: 10),
                          const Text('加载失败'),
                          const SizedBox(height: 6),
                          Text(
                            snapshot.error.toString(),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () =>
                                setState(() => _reload(force: true)),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (sections.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 120),
                    child: Center(child: Text('暂无内容')),
                  )
                else
                  for (final section in sections) _SectionView(section: section),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionView extends ConsumerWidget {
  const _SectionView({required this.section});
  final HomeSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(section.title, style: Theme.of(context).textTheme.titleLarge),
              ),
              Glass(
                borderRadius: 14,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text(
                  '${section.tracks.length} 首',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 204,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: section.tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final track = section.tracks[index];
              return _TrackCard(
                track: track,
                onTap: () {
                  ref
                      .read(playerControllerProvider.notifier)
                      .playTracks(section.tracks, index);
                },
                onMore: () => showTrackActions(context, ref, track),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({required this.track, required this.onTap, this.onMore});
  final Track track;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 140,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onMore,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.18),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    track.coverUrl == null
                        ? Container(
                            color: scheme.primaryContainer,
                            child: Icon(Icons.music_note, size: 48, color: scheme.onPrimaryContainer),
                          )
                        : Image.network(
                            track.coverUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              color: scheme.primaryContainer,
                              child: Icon(Icons.music_note, size: 48, color: scheme.onPrimaryContainer),
                            ),
                          ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.35)],
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.24),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.5)),
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                      ),
                    ),
                    if (onMore != null)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: GestureDetector(
                          onTap: onMore,
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.28),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.more_horiz_rounded,
                                color: Colors.white, size: 18),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}
