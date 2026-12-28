import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> with AutomaticKeepAliveClientMixin<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  final List<Track> _tracks = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  String _lastQuery = '';
  String? _error;
  // 代次令牌：每次新搜索递增，旧搜索/旧分页的慢响应回来时直接丢弃，
  // 不污染新列表、不改新搜索的页码与 loading 状态。
  int _searchGeneration = 0;

  /// 按 track id 去重后追加（同一页内重复、与已加载重复都跳过）。
  void _addDeduped(List<Track> result) {
    final seen = _tracks.map((t) => t.id).toSet();
    for (final track in result) {
      if (seen.add(track.id)) _tracks.add(track);
    }
  }

  Future<void> _search([String? value]) async {
    final query = (value ?? _controller.text).trim();
    if (query.isEmpty) return;
    final generation = ++_searchGeneration;
    _lastQuery = query;
    ref.read(searchHistoryControllerProvider.notifier).add(query);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _tracks.clear();
      _page = 1;
      _hasMore = false;
    });
    try {
      final result = await ref.read(biliSourceProvider).search(query, page: 1);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _addDeduped(result);
        _hasMore = result.length >= 20;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    // 分页属于当前这次搜索：不递增代次，但新搜索递增后本页结果即过期。
    final generation = _searchGeneration;
    final query = _lastQuery;
    final next = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final result = await ref.read(biliSourceProvider).search(query, page: next);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _page = next;
        _addDeduped(result);
        // hasMore 按原始返回条数判断：整页都是重复项时仍可继续翻下一页。
        _hasMore = result.length >= 20;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() => _loadingMore = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text('搜索', style: Theme.of(context).textTheme.headlineLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Glass(
              borderRadius: 30,
              blur: 22,
              padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: '搜歌名、歌手或 UP 主',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onSubmitted: _search,
                    ),
                  ),
                  GestureDetector(
                    onTap: _search,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.arrow_forward_rounded, color: scheme.onPrimary, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: _buildBody(context, scheme)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('搜索失败：$_error', textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(onPressed: _search, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    if (_lastQuery.isEmpty) {
      return _SearchHistoryView(
        onTap: (value) {
          _controller.text = value;
          _search(value);
        },
      );
    }
    if (_tracks.isEmpty) {
      return Center(child: Text('没有找到「$_lastQuery」'));
    }
    final count = _tracks.length + (_hasMore ? 1 : 0);
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 180),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index >= _tracks.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: _loadingMore
                  ? const CircularProgressIndicator()
                  : TextButton(onPressed: _loadMore, child: const Text('加载更多')),
            ),
          );
        }
        final track = _tracks[index];
        return Glass(
          borderRadius: 24,
          padding: const EdgeInsets.all(10),
          onTap: () {
            ref.read(playerControllerProvider.notifier).playTracks(_tracks, index);
          },
          onLongPress: () => showTrackActions(context, ref, track),
          child: Row(
            children: [
              _Cover(url: track.coverUrl, size: 52),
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
                    Text(track.artist.isEmpty ? '未知歌手' : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            )),
                  ],
                ),
              ),
              if (track.duration != null)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    _fmtDuration(track.duration!),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              IconButton(
                tooltip: '更多',
                icon: const Icon(Icons.more_vert_rounded),
                onPressed: () => showTrackActions(context, ref, track),
              ),
            ],
          ),
        );
      },
    );
  }

  String _fmtDuration(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url, required this.size});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: size,
      height: size,
      color: scheme.primaryContainer,
      child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
    );
    if (url == null || url!.isEmpty) {
      return ClipRRect(borderRadius: BorderRadius.circular(16), child: fallback);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.network(
        url!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

class _SearchHistoryView extends ConsumerWidget {
  const _SearchHistoryView({required this.onTap});
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(searchHistoryControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    if (history.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.travel_explore_rounded, size: 56, color: scheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text('输入关键词开始找歌', style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 180),
      children: [
        Row(
          children: [
            Expanded(child: Text('搜索历史', style: Theme.of(context).textTheme.titleMedium)),
            TextButton(
              onPressed: () => ref.read(searchHistoryControllerProvider.notifier).clear(),
              child: const Text('清空'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in history)
              GestureDetector(
                onTap: () => onTap(item),
                child: Glass(
                  borderRadius: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text(item, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
