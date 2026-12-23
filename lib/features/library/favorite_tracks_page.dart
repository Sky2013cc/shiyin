import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';

class FavoriteTracksPage extends ConsumerStatefulWidget {
  const FavoriteTracksPage({super.key, required this.folder});
  final FavoriteFolder folder;

  @override
  ConsumerState<FavoriteTracksPage> createState() => _FavoriteTracksPageState();
}

class _FavoriteTracksPageState extends ConsumerState<FavoriteTracksPage> {
  late Future<List<Track>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(biliSourceProvider).favoriteTracks(widget.folder.id);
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
                    ],
                  ),
                ),
                Expanded(
                  child: FutureBuilder<List<Track>>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return Center(child: Text('加载失败：${snapshot.error}'));
                      }
                      final tracks = snapshot.data ?? const <Track>[];
                      if (tracks.isEmpty) {
                        return const Center(child: Text('收藏夹是空的'));
                      }
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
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
                                      Text(track.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                                color: scheme.onSurfaceVariant,
                                              )),
                                    ],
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
          ),
        ],
      ),
    );
  }
}
