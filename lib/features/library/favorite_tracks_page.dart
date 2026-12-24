import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';

class FavoriteTracksPage extends ConsumerStatefulWidget {
  const FavoriteTracksPage({super.key, required this.folder, this.autoplay = false});
  final FavoriteFolder folder;
  final bool autoplay;

  @override
  ConsumerState<FavoriteTracksPage> createState() => _FavoriteTracksPageState();
}

class _FavoriteTracksPageState extends ConsumerState<FavoriteTracksPage> {
  final List<Track> _tracks = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFirst().then((_) {
      if (mounted && widget.autoplay && _tracks.isNotEmpty) {
        _playAll();
      }
    });
  }

  Future<void> _playAll() async {
    if (_tracks.isEmpty) return;
    // 先把收藏夹剩余页拉完，再整夹一键播放（最多 10 页，防止超大收藏夹卡住）
    var guard = 0;
    while (_hasMore && guard < 10) {
      guard++;
      if (!mounted) return;
      final next = _page + 1;
      try {
        final result = await ref
            .read(biliSourceProvider)
            .favoriteTracks(widget.folder.id, page: next);
        if (!mounted) return;
        if (result.isEmpty) {
          setState(() => _hasMore = false);
          break;
        }
        setState(() {
          _page = next;
          _tracks.addAll(result);
          _hasMore = result.length >= 20;
        });
      } catch (_) {
        break;
      }
    }
    if (!mounted || _tracks.isEmpty) return;
    await ref.read(playerControllerProvider.notifier).playTracks(_tracks, 0);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('开始播放「${widget.folder.title}」共 ${_tracks.length} 首')),
      );
    }
  }

  Future<void> _loadFirst() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref.read(biliSourceProvider).favoriteTracks(widget.folder.id, page: 1);
      if (!mounted) return;
      setState(() {
        _tracks
          ..clear()
          ..addAll(result);
        _page = 1;
        _hasMore = result.length >= 20;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final result = await ref.read(biliSourceProvider).favoriteTracks(widget.folder.id, page: next);
      if (!mounted) return;
      setState(() {
        _page = next;
        _tracks.addAll(result);
        _hasMore = result.length >= 20;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                        child: Text(widget.folder.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge),
                      ),
                      if (_tracks.isNotEmpty)
                        FilledButton.icon(
                          icon: const Icon(Icons.play_arrow_rounded, size: 20),
                          label: const Text('全部播放'),
                          onPressed: _playAll,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Text('加载失败：$_error', textAlign: TextAlign.center),
                                  ),
                                  FilledButton(onPressed: _loadFirst, child: const Text('重试')),
                                ],
                              ),
                            )
                          : _tracks.isEmpty
                              ? const Center(child: Text('收藏夹是空的'))
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                                  itemCount: _tracks.length + (_hasMore ? 1 : 0),
                                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    if (index >= _tracks.length) {
                                      return Center(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 12),
                                          child: _loadingMore
                                              ? const CircularProgressIndicator()
                                              : TextButton(
                                                  onPressed: _loadMore,
                                                  child: const Text('加载更多'),
                                                ),
                                        ),
                                      );
                                    }
                                    final track = _tracks[index];
                                    return Glass(
                                      borderRadius: 24,
                                      padding: const EdgeInsets.all(10),
                                      onTap: () {
                                        ref
                                            .read(playerControllerProvider.notifier)
                                            .playTracks(_tracks, index);
                                      },
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(16),
                                            child: track.coverUrl == null
                                                ? Container(
                                                    width: 52,
                                                    height: 52,
                                                    color: scheme.primaryContainer,
                                                    child: Icon(Icons.music_note,
                                                        color: scheme.onPrimaryContainer),
                                                  )
                                                : Image.network(
                                                    track.coverUrl!,
                                                    width: 52,
                                                    height: 52,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) => Container(
                                                      width: 52,
                                                      height: 52,
                                                      color: scheme.primaryContainer,
                                                      child: Icon(Icons.music_note,
                                                          color: scheme.onPrimaryContainer),
                                                    ),
                                                  ),
                                          ),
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
                                                Text(
                                                    track.artist.isEmpty
                                                        ? '未知歌手'
                                                        : track.artist,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(color: scheme.onSurfaceVariant)),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: '更多',
                                            icon: const Icon(Icons.more_vert_rounded),
                                            onPressed: () =>
                                                showTrackActions(context, ref, track),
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
