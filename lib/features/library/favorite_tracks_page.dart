import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';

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
    return Scaffold(
      appBar: AppBar(title: Text(widget.folder.title)),
      body: FutureBuilder<List<Track>>(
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
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return ListTile(
                leading: track.coverUrl == null
                    ? const CircleAvatar(child: Icon(Icons.music_note))
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.network(
                          track.coverUrl!,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const CircleAvatar(child: Icon(Icons.music_note)),
                        ),
                      ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  ref
                      .read(playerControllerProvider.notifier)
                      .playTracks(tracks, index);
                },
              );
            },
          );
        },
      ),
    );
  }
}
