import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/track.dart';
import 'features/home/discover_page.dart';
import 'features/library/library_page.dart';
import 'features/player/player_page.dart';
import 'features/search/search_page.dart';
import 'features/settings/update_flow.dart';
import 'state/player_controller.dart';
import 'state/playback_settings.dart';
import 'state/providers.dart';
import 'ui/ambient_background.dart';
import 'ui/glass.dart';
import 'ui/glass_nav_bar.dart';
import 'ui/theme.dart';
import 'features/player/native_bridge.dart';

class ShiyinApp extends ConsumerWidget {
  const ShiyinApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSettings = ref.watch(themeControllerProvider);
    final seed = Color(themeSettings.seedValue);
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final dynamicOn = themeSettings.dynamicColor;
        return MaterialApp(
          title: '拾音',
          debugShowCheckedModeBanner: false,
          theme: ShiyinTheme.light(seed, dynamicOn ? lightDynamic : null),
          darkTheme: ShiyinTheme.dark(seed, dynamicOn ? darkDynamic : null),
          themeMode: themeSettings.mode,
          builder: (context, child) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness:
                    dark ? Brightness.light : Brightness.dark,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarIconBrightness:
                    dark ? Brightness.light : Brightness.dark,
                systemNavigationBarDividerColor: Colors.transparent,
                systemNavigationBarContrastEnforced: false,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const _SplashGate(),
        );
      },
    );
  }
}

/// 启动页：先展示品牌页约 1.1 秒，再淡入主界面。
class _SplashGate extends StatefulWidget {
  const _SplashGate();

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<_SplashGate> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      child: _done
          ? const HomeShell()
          : Scaffold(
              key: const ValueKey('splash'),
              backgroundColor: scheme.surface,
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        color: scheme.primaryContainer,
                      ),
                      child: Icon(Icons.graphic_eq_rounded,
                          size: 52, color: scheme.onPrimaryContainer),
                    ),
                    const SizedBox(height: 20),
                    Text('拾音',
                        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 4,
                            )),
                    const SizedBox(height: 6),
                    Text('SoundPick · 听见喜欢的每一首',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            )),
                  ],
                ),
              ),
            ),
    );
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  final PageController _pageController = PageController();
  final ValueNotifier<double> _pagePosition = ValueNotifier<double>(0);
  int _index = 0;
  bool _wakelockOn = false;
  bool _wakelockDesired = false;
  bool _wakelockApplying = false;
  ProviderSubscription<PlaybackSettings>? _playbackSubscription;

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
  void initState() {
    super.initState();
    _pageController.addListener(_onPageScroll);
    // wakelock 是副作用，放在设置监听里处理，不在 build 中执行。
    _playbackSubscription = ref.listenManual<PlaybackSettings>(
      playbackSettingsProvider,
      (_, __) => _updateWakelock(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _updateWakelock();
        maybeAutoCheckUpdate(context, ref);
        NativeBridge.requestNotificationPermission();
      }
    });
  }

  @override
  void dispose() {
    _playbackSubscription?.close();
    if (_wakelockOn) {
      _wakelockOn = false;
      WakelockPlus.disable().catchError((_) {});
    }
    _pageController.removeListener(_onPageScroll);
    _pageController.dispose();
    _pagePosition.dispose();
    super.dispose();
  }

  void _onPageScroll() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page;
    if (page != null) {
      _pagePosition.value =
          page.clamp(0.0, (_pages.length - 1).toDouble()).toDouble();
    }
  }

  /// 导航栏拖动时直接滚动 PageView，让指示器与页面跟手。
  void _dragPage(double page) {
    if (!_pageController.hasClients) return;
    final position = _pageController.position;
    final target = (page * position.viewportDimension)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((position.pixels - target).abs() > 0.01) {
      position.jumpTo(target);
    }
  }

  void _goTo(int i) {
    if (i < 0 || i >= _pages.length) return;
    if (i != _index) {
      HapticFeedback.selectionClick();
      setState(() => _index = i);
      _updateWakelock();
    }
    _pageController.animateToPage(
      i,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildPager() {
    return PageView(
      controller: _pageController,
      physics: const ClampingScrollPhysics(),
      onPageChanged: (i) {
        setState(() => _index = i);
        _updateWakelock();
      },
      children: [
        for (var i = 0; i < _pages.length; i++)
          _TabCard(
            index: i,
            controller: _pageController,
            child: _pages[i],
          ),
      ],
    );
  }

  /// 播放页常亮：根据当前页与设置计算期望状态，异步应用。
  /// 失败时不更新 _wakelockOn，下一次状态变化会重试。
  void _updateWakelock() {
    if (!mounted) return;
    _wakelockDesired =
        _index == 3 && ref.read(playbackSettingsProvider).keepAwake;
    if (_wakelockApplying || _wakelockDesired == _wakelockOn) return;
    _wakelockApplying = true;
    () async {
      try {
        while (mounted && _wakelockDesired != _wakelockOn) {
          final target = _wakelockDesired;
          if (target) {
            await WakelockPlus.enable();
          } else {
            await WakelockPlus.disable();
          }
          _wakelockOn = target;
        }
      } catch (_) {
        // 保持 _wakelockOn 不变，下一次 _updateWakelock 会重试。
      } finally {
        _wakelockApplying = false;
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerControllerProvider);
    final track = player.currentTrack;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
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
                              onChanged: _goTo,
                              items: _navItems,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 1040),
                                      child: _buildPager(),
                                    ),
                                  ),
                                ),
                                if (track != null && _index != 3)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 720),
                                        child: _MiniPlayer(
                                          track: track,
                                          playing: player.playing,
                                          onOpen: () => _goTo(3),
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
                          Expanded(child: _buildPager()),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                SizeTransition(
                              sizeFactor: animation,
                              axisAlignment: -1,
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                            child: track != null && _index != 3
                                ? Padding(
                                    key: ValueKey('mini-${track.id}'),
                                    padding:
                                        const EdgeInsets.fromLTRB(14, 0, 14, 10),
                                    child: _MiniPlayer(
                                      track: track,
                                      playing: player.playing,
                                      onOpen: () => _goTo(3),
                                    ),
                                  )
                                : const SizedBox.shrink(key: ValueKey('mini-none')),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                            child: GlassNavBar(
                              index: _index,
                              onChanged: _goTo,
                              items: _navItems,
                              position: _pagePosition,
                              onDrag: _dragPage,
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

/// PageView 单项：左右滑动时轻微缩放 + 淡出，形成「卡片切换」的层次感。
class _TabCard extends StatelessWidget {
  const _TabCard({
    required this.index,
    required this.controller,
    required this.child,
  });

  final int index;
  final PageController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        double page = index.toDouble();
        if (controller.hasClients && controller.position.haveDimensions) {
          page = controller.page ?? page;
        }
        final delta = (page - index).abs().clamp(0.0, 1.0);
        final scale = 1.0 - delta * 0.055;
        final opacity = (1.0 - delta * 0.45).clamp(0.55, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: child,
          ),
        );
      },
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      onTap: onOpen,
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
            tooltip: playing ? '暂停' : '播放',
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            onPressed: controller.togglePlay,
          ),
          IconButton(
            tooltip: '下一首',
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: () => controller.next(),
          ),
        ],
      ),
    );
  }
}
