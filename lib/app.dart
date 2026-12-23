import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/models/track.dart';
import 'features/home/discover_page.dart';
import 'features/library/library_page.dart';
import 'features/player/player_page.dart';
import 'features/search/search_page.dart';
import 'state/player_controller.dart';
import 'state/providers.dart';
import 'ui/ambient_background.dart';
import 'ui/glass.dart';
import 'ui/glass_nav_bar.dart';
import 'ui/theme.dart';

class ShiyinApp extends ConsumerWidget {
  const ShiyinApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSettings = ref.watch(themeControllerProvider);
    final seed = Color(themeSettings.seedValue);
    return MaterialApp(
      title: '拾音',
      debugShowCheckedModeBanner: false,
      theme: ShiyinTheme.light(seed),
      darkTheme: ShiyinTheme.dark(seed),
      themeMode: themeSettings.mode,
      home: const HomeShell(),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  static const _pages = <Widget>[
    DiscoverPage(),
    SearchPage(),
    LibraryPage(),
    PlayerPage(),
  ];

  static const _navItems = <GlassNavItem>[
    GlassNavItem(Icons.explore_outlined, Icons.explore, '发现'),
    GlassNavItem(Icons.search_rounded, Icons.search_rounded, '搜索'),
    GlassNavItem(Icons.library_music_outlined, Icons.library_music, '我的'),
    GlassNavItem(Icons.play_circle_outline, Icons.play_circle, '播放'),
  ];

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerControllerProvider);
    final track = player.currentTrack;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          final content = IndexedStack(index: _index, children: _pages);
          return Stack(
            children: [
              const Positioned.fill(child: AmbientBackground()),
              SafeArea(
                child: wide
                    ? Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 0, 14),
                            child: GlassSideNav(
                              index: _index,
                              onChanged: (i) => setState(() => _index = i),
                              items: _navItems,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 1040),
                                      child: content,
                                    ),
                                  ),
                                ),
                                if (track != null && _index != 3)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(maxWidth: 720),
                                        child: _MiniPlayer(
                                          track: track,
                                          playing: player.playing,
                                          onOpen: () => setState(() => _index = 3),
                                        ),
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: 14),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(child: content),
                          if (track != null && _index != 3)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                              child: _MiniPlayer(
                                track: track,
                                playing: player.playing,
                                onOpen: () => setState(() => _index = 3),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                            child: GlassNavBar(
                              index: _index,
                              onChanged: (i) => setState(() => _index = i),
                              items: _navItems,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MiniPlayer extends ConsumerWidget {
  const _MiniPlayer({
    required this.track,
    required this.playing,
    required this.onOpen,
  });

  final Track track;
  final bool playing;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(playerControllerProvider.notifier);
    return Glass(
      borderRadius: 26,
      blur: 24,
      onTap: onOpen,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.10),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 42,
              height: 42,
              child: track.coverUrl == null
                  ? Container(
                      color: scheme.primaryContainer,
                      child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
                    )
                  : Image.network(
                      track.coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: scheme.primaryContainer,
                        child: Icon(Icons.music_note, color: scheme.onPrimaryContainer),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        )),
              ],
            ),
          ),
          IconButton(
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            onPressed: controller.togglePlay,
          ),
          IconButton(
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: () => controller.next(),
          ),
        ],
      ),
    );
  }
}
