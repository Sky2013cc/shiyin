import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final TextEditingController _controller = TextEditingController();
  Future<List<Track>>? _future;
  String _lastQuery = '';

  void _search([String? value]) {
    final query = (value ?? _controller.text).trim();
    if (query.isEmpty) return;
    _lastQuery = query;
    setState(() {
      _future = ref.read(biliSourceProvider).search(query);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          Expanded(
            child: _future == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.travel_explore_rounded, size: 56, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 10),
                        Text('输入关键词开始找歌', style: TextStyle(color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  )
                : FutureBuilder<List<Track>>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(child: Text('搜索失败：${snapshot.error}'));
                      }
                      final tracks = snapshot.data ?? const <Track>[];
                      if (tracks.isEmpty) {
                        return Center(child: Text('没有找到「$_lastQuery」'));
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 180),
                        itemCount: tracks.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final track = tracks[index];
                          return Glass(
                            borderRadius: 24,
                            padding: const EdgeInsets.all(10),
                            onTap: () {
                              ref
                                  .read(playerControllerProvider.notifier)
                                  .playTracks(tracks, index);
                            },
                            child: Row(
                              children: [
                                _Cover(url: track.coverUrl, size: 52),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 4),
                                      Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              )),
                                    ],
                                  ),
                                ),
                                if (track.duration != null)
                                  Padding(
                                    padding: const EdgeInsets.only(left: 8, right: 6),
                                    child: Text(
                                      _fmtDuration(track.duration!),
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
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
