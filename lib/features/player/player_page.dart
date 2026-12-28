import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/lyric.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/playback_settings.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import '../../source/bilibili/bili_source.dart';
import '../ai/ai_gate.dart';
import '../ai/ai_tuning_page.dart';
import '../effects/effects_page.dart';
import 'native_bridge.dart';
import 'queue_page.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 按字段 select 切片：position 高频更新只重建 _SeekBar（它自己
    // watch position/duration），封面/标题/控件/歌词面板不再随进度
    // 每 tick 整页重建。currentTrack 是队列里的同一对象实例，
    // position 变化时 copyWith 保留原 queue，select 比较稳定不误报。
    final track = ref.watch(
      playerControllerProvider.select((state) => state.currentTrack),
    );
    final controller = ref.read(playerControllerProvider.notifier);
    final effects = ref.watch(effectsControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    if (track == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Glass(
                width: 108,
                height: 108,
                borderRadius: 40,
                child: Icon(Icons.music_note_rounded, size: 52, color: scheme.primary),
              ),
              const SizedBox(height: 16),
              Text('还没有在播的歌曲',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      )),
            ],
          ),
        ),
      );
    }
    final qualityPref = ref.watch(settingsControllerProvider);
    final qualityLabelRaw = ref.watch(
      playerControllerProvider.select((state) => state.qualityLabel),
    );
    final qualityLabel =
        qualityLabelRaw.isNotEmpty ? qualityLabelRaw : _prefLabel(qualityPref);
    final speed = ref.watch(
      playerControllerProvider.select((state) => state.speed),
    );
    // 睡眠剩余分钟：selector 每次状态变化都算，但只在分钟数变化时
    // 才重建，标签不会因不再随 position 重建而过期。
    final sleepMins = ref.watch(
      playerControllerProvider.select((state) => state.sleepAt == null
          ? null
          : state.sleepAt!.difference(DateTime.now()).inMinutes),
    );
    final error = ref.watch(
      playerControllerProvider.select((state) => state.error),
    );
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.playing),
    );
    final loading = ref.watch(
      playerControllerProvider.select((state) => state.loading),
    );
    final shuffle = ref.watch(
      playerControllerProvider.select((state) => state.shuffle),
    );
    final repeatMode = ref.watch(
      playerControllerProvider.select((state) => state.repeatMode),
    );

    final header = Row(
      children: [
        Expanded(
          child: Text('正在播放', style: Theme.of(context).textTheme.headlineMedium),
        ),
        Glass(
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          onTap: () => _showQualitySheet(context, ref),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.graphic_eq_rounded, size: 15, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                qualityLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Glass(
          width: 44,
          height: 44,
          borderRadius: 22,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const QueuePage()),
            );
          },
          child: const Icon(Icons.queue_music_rounded, size: 22),
        ),
        const SizedBox(width: 8),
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
          onTap: () => showDownloadQualitySheet(context, ref, track),
          child: const Icon(Icons.download_for_offline_outlined, size: 22),
        ),
      ],
    );

    Widget coverFallback() => Container(
          color: scheme.primaryContainer,
          child: Icon(Icons.music_note_rounded,
              size: 72, color: scheme.onPrimaryContainer),
        );

    Widget coverChild() {
      final local = track.extra['localCover'];
      if (local != null && local.isNotEmpty && File(local).existsSync()) {
        return Image.file(
          File(local),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => coverFallback(),
        );
      }
      final url = track.coverUrl;
      if (url == null || url.isEmpty) return coverFallback();
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => coverFallback(),
      );
    }

    Widget cover(double size) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(36),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.28),
              blurRadius: 34,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(36),
          child: coverChild(),
        ),
      );
    }

    final titleBlock = Column(
      children: [
        GestureDetector(
          onLongPress: () => showTrackActions(context, ref, track),
          child: Text(track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge),
        ),
        const SizedBox(height: 4),
        Text(track.artist.isEmpty ? '未知歌手' : track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                )),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniChip(
              icon: Icons.speed_rounded,
              label: (speed == speed.roundToDouble()
                      ? speed.toInt().toString()
                      : speed.toString()) +
                  'x',
              onTap: controller.cycleSpeed,
            ),
            _MiniChip(
              icon: Icons.bedtime_outlined,
              label: sleepMins == null ? '睡眠定时' : _sleepLabel(sleepMins),
              onTap: () => _showSleepSheet(context, controller),
            ),
            const SizedBox(width: 8),
            _MiniChip(
              icon: Icons.auto_fix_high_rounded,
              label: effects.isAi && effects.aiTuning?.trackId == track.id
                  ? 'AI调音 · ${effects.aiTuning!.keyword}'
                  : 'AI调音',
              onTap: () => _openAiTuning(context, ref, track),
            ),
          ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(error,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.error, fontSize: 12)),
          ),
      ],
    );

    final controls = Glass(
      borderRadius: 30,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _Waveform(playing: playing),
          ),
          _SeekBar(
            fallbackMaxMs: (track.duration?.inMilliseconds ?? 1).toDouble(),
            onSeek: (value) {
              controller.seek(Duration(milliseconds: value.round()));
            },
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: shuffle ? scheme.primary : scheme.onSurfaceVariant,
                ),
                onPressed: controller.toggleShuffle,
              ),
              IconButton(
                iconSize: 34,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: controller.previous,
              ),
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: IconButton(
                  iconSize: 36,
                  color: scheme.onPrimary,
                  icon: Icon(
                    loading
                        ? Icons.hourglass_top_rounded
                        : (playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                  ),
                  onPressed: loading
                      ? null
                      : () {
                          HapticFeedback.mediumImpact();
                          controller.togglePlay();
                        },
                ),
              ),
              IconButton(
                iconSize: 34,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  controller.next();
                },
              ),
              IconButton(
                icon: Icon(
                  repeatMode == LoopMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: repeatMode == LoopMode.none
                      ? scheme.onSurfaceVariant
                      : scheme.primary,
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  controller.cycleLoopMode();
                },
              ),
            ],
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          if (!wide) {
            final coverSize = (constraints.maxHeight * 0.23).clamp(96.0, 168.0);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: Column(
                children: [
                  header,
                  const SizedBox(height: 4),
                  cover(coverSize),
                  const SizedBox(height: 6),
                  titleBlock,
                  const SizedBox(height: 4),
                  controls,
                  const SizedBox(height: 4),
                  Expanded(child: _MediaPanel(track: track)),
                ],
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(28, 14, 28, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                const SizedBox(height: 14),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 5,
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              cover(260),
                              const SizedBox(height: 16),
                              titleBlock,
                              const SizedBox(height: 12),
                              controls,
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        flex: 4,
                        child: _MediaPanel(track: track),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _sleepLabel(int mins) {
    if (mins <= 0) return '定时中';
    return '定时 $mins 分钟';
  }

  Future<void> _openAiTuning(BuildContext context, WidgetRef ref, Track track) async {
    final ok = await ensureAiReady(context, ref);
    if (!ok || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AiTuningPage(track: track)),
    );
  }

  void _showSleepSheet(BuildContext context, PlayerController controller) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Glass(
              borderRadius: 32,
              blur: 28,
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('睡眠定时', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mins in [15, 30, 45, 60, 90])
                        GestureDetector(
                          onTap: () {
                            controller.setSleepTimer(Duration(minutes: mins));
                            Navigator.of(sheetContext).pop();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text('$mins 分钟',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onPrimaryContainer,
                                )),
                          ),
                        ),
                      GestureDetector(
                        onTap: () {
                          controller.setSleepTimer(null);
                          Navigator.of(sheetContext).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: const Text('关闭定时', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static String _prefLabel(String pref) {
    switch (pref) {
      case 'hires':
        return 'Hi-Res';
      case 'standard':
        return '标准';
      default:
        return '自动';
    }
  }

  void _showQualitySheet(BuildContext context, WidgetRef ref) {
    final current = ref.read(settingsControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    const options = <List<String>>[
      ['auto', '自动（最高可用）'],
      ['hires', 'Hi-Res / 无损优先'],
      ['standard', '标准（非无损）'],
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Glass(
              borderRadius: 32,
              blur: 28,
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('播放音质', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Hi-Res 需要登录大会员账号；音源没有无损时会自动回退到最高码率',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 10),
                  for (final option in options)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        selected: current == option[0],
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                        title: Text(option[1],
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: current == option[0]
                            ? Icon(Icons.check_circle_rounded, color: scheme.primary)
                            : null,
                        onTap: () async {
                          Navigator.of(sheetContext).pop();
                          await ref
                              .read(settingsControllerProvider.notifier)
                              .setQuality(option[0]);
                          await ref.read(playerControllerProvider.notifier).reloadCurrent();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

}

/// 进度条：自己 select watch position/duration，进度高频更新只重建
/// 这一个小组件，不连带整页。拖动期间只在本地显示目标位置，松手
/// 才 seek 一次，避免拖动过程向播放器连发 seek 导致反复缓冲。
class _SeekBar extends ConsumerStatefulWidget {
  const _SeekBar({
    required this.fallbackMaxMs,
    required this.onSeek,
  });

  /// 播放器 duration 未知时用曲目元数据时长兜底。
  final double fallbackMaxMs;
  final ValueChanged<double> onSeek;

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _dragMs;

  static String _fmtMs(double ms) {
    final d = Duration(milliseconds: ms.round());
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    final duration = ref.watch(
      playerControllerProvider.select((state) => state.duration),
    );
    final rawMaxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : widget.fallbackMaxMs;
    final maxMs = rawMaxMs <= 0 ? 1.0 : rawMaxMs;
    final positionMs =
        position.inMilliseconds.clamp(0, maxMs.round()).toDouble();
    final value = (_dragMs ?? positionMs).clamp(0.0, maxMs);
    final labelStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        );
    return Column(
      children: [
        Slider(
          value: value,
          max: maxMs,
          onChangeStart: (v) => setState(() => _dragMs = v),
          onChanged: (v) => setState(() => _dragMs = v),
          onChangeEnd: (v) {
            setState(() => _dragMs = null);
            widget.onSeek(v.clamp(0.0, maxMs));
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_fmtMs(value), style: labelStyle),
              Text(_fmtMs(maxMs), style: labelStyle),
            ],
          ),
        ),
      ],
    );
  }
}

class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({super.key, required this.track});
  final Track track;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  Future<Lyric?>? _future;
  String _lastOverlayText = '';
  bool _lastOverlayPlaying = false;

  void _syncDesktopOverlay(String text, bool playing) {
    final prefs = ref.read(playbackSettingsProvider);
    if (!prefs.desktopLyrics) return;
    if (text == _lastOverlayText && playing == _lastOverlayPlaying) return;
    _lastOverlayText = text;
    _lastOverlayPlaying = playing;
    NativeBridge.setLyricOverlay(enabled: true, text: text, playing: playing)
        .then((ok) {
      if (!ok && mounted) {
        ref.read(playbackSettingsProvider.notifier).setDesktopLyrics(false);
      }
    });
  }
  final ScrollController _scrollController = ScrollController();
  int _lastActive = -1;
  String? _providerId;
  String? _manualQuery;
  int _offsetMs = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) {
      _lastActive = -1;
      _manualQuery = null;
      _load();
    }
  }

  Track get _effectiveTrack {
    final q = _manualQuery;
    if (q == null || q.isEmpty) return widget.track;
    return widget.track.copyWith(title: q, artist: '');
  }

  void _load() {
    setState(() {
      _future = ref
          .read(lyricsServiceProvider)
          .fetchLyrics(_effectiveTrack, providerId: _providerId);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _openLyricsMenu() async {
    final scheme = Theme.of(context).colorScheme;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        Widget item(String value, String label, {bool selected = false}) {
          return ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: selected ? Icon(Icons.check_circle_rounded, color: scheme.primary) : null,
            onTap: () => Navigator.of(sheetContext).pop(value),
          );
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Glass(
              borderRadius: 32,
              blur: 28,
              padding: const EdgeInsets.all(14),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 6),
                      child: Text('歌词设置', style: Theme.of(context).textTheme.titleLarge),
                    ),
                    item('auto', '自动选择（B站字幕优先）', selected: _providerId == null),
                    item('bilibili-subtitle', '仅使用 B 站字幕', selected: _providerId == 'bilibili-subtitle'),
                    item('lrclib', '仅使用 LRCLIB', selected: _providerId == 'lrclib'),
                    const Divider(),
                    item('manual', '手动搜索歌词'),
                    item('earlier', '歌词提前 0.5 秒'),
                    item('later', '歌词延后 0.5 秒'),
                    item('reset_offset', '重置偏移'),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'auto':
        _providerId = null;
        _load();
      case 'bilibili-subtitle':
      case 'lrclib':
        _providerId = action;
        _load();
      case 'manual':
        await _manualSearch();
      case 'earlier':
        setState(() => _offsetMs += 500);
      case 'later':
        setState(() => _offsetMs -= 500);
      case 'reset_offset':
        setState(() => _offsetMs = 0);
    }
  }

  Future<void> _manualSearch() async {
    final controller = TextEditingController(text: _manualQuery ?? widget.track.title);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        title: const Text('搜索歌词'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入歌名 / 歌手'),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('搜索'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (value != null && value.trim().isNotEmpty) {
      _manualQuery = value.trim();
      _providerId = 'lrclib';
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    final playing = ref.watch(
      playerControllerProvider.select((state) => state.playing),
    );
    final scheme = Theme.of(context).colorScheme;
    // 「歌词提前」把 _offsetMs 加正：adjusted 需随之变大，歌词行才更早
    // 成为当前行。此前用减号，提前/延后方向正好反了。
    final adjusted = position + Duration(milliseconds: _offsetMs);
    return Glass(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: FutureBuilder<Lyric?>(
        future: _future,
        builder: (context, snapshot) {
          final lyric = snapshot.data;
          final header = Row(
            children: [
              Expanded(
                child: Text(
                  lyric == null || lyric.isEmpty
                      ? '歌词'
                      : '${lyric.source}${_offsetMs != 0 ? ' · 偏移 ${(_offsetMs / 1000).toStringAsFixed(1)}s' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              IconButton(
                tooltip: '歌词设置',
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
                onPressed: _openLyricsMenu,
              ),
            ],
          );
          Widget body;
          if (snapshot.connectionState == ConnectionState.waiting) {
            body = const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            // 区分“加载失败”和“没有歌词”：网络错误要给重试入口，
            // 不能伪装成没有歌词误导用户。
            body = Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('歌词加载失败，请检查网络后重试',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                ],
              ),
            );
          } else if (lyric == null || lyric.isEmpty) {
            body = Center(
              child: Text('没有找到歌词，点右上角可手动搜索',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            );
          } else {
            int active = -1;
            if (lyric.synced) {
              for (var i = 0; i < lyric.lines.length; i++) {
                if (lyric.lines[i].time <= adjusted) {
                  active = i;
                } else {
                  break;
                }
              }
              if (active != _lastActive) {
                _lastActive = active;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!_scrollController.hasClients || active < 0) return;
                  final target = (active * 44.0).clamp(
                    0.0,
                    _scrollController.position.maxScrollExtent,
                  );
                  _scrollController.animateTo(
                    target,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                  );
                });
              }
            }
            // 桌面歌词悬浮窗：跟随当前高亮行
            final overlayText = lyric.synced
                ? (active >= 0 ? lyric.lines[active].text : '♪ 拾音')
                : (lyric.lines.isNotEmpty ? lyric.lines.first.text : '♪ 拾音');
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _syncDesktopOverlay(overlayText, playing);
            });
            body = ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              itemCount: lyric.lines.length,
              itemBuilder: (context, index) {
                final isActive = index == active;
                return SizedBox(
                  height: 44,
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        fontSize: isActive ? 17 : 14,
                        fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                        color: isActive
                            ? scheme.primary
                            : scheme.onSurfaceVariant.withValues(alpha: 0.85),
                      ),
                      child: Text(
                        lyric.lines[index].text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                );
              },
            );
          }
          return Column(
            children: [
              header,
              const Divider(height: 1),
              Expanded(child: body),
            ],
          );
        },
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                )),
          ],
        ),
      ),
    );
  }
}


/// 动态音波：播放时跳动，暂停时静止。
class _Waveform extends StatefulWidget {
  final bool playing;
  const _Waveform({required this.playing});

  @override
  State<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<_Waveform> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _Waveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 14,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value * 6.28318;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(22, (i) {
              final a = math.sin(t + i * 0.55).abs();
              final b = math.sin(t * 0.5 + i * 1.3).abs();
              final amp = 0.2 + 0.8 * ((a * 0.65 + b * 0.35));
              final h = widget.playing ? 3.0 + 11.0 * amp : 3.0 + (i % 3) * 1.2;
              return Container(
                width: 3,
                height: h.clamp(2.0, 14.0),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: scheme.primary
                      .withValues(alpha: widget.playing ? 0.85 : 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// 播放页右侧/底部面板：歌词 / 评论 两个分栏。
class _MediaPanel extends ConsumerStatefulWidget {
  final Track track;
  const _MediaPanel({required this.track});

  @override
  ConsumerState<_MediaPanel> createState() => _MediaPanelState();
}

class _MediaPanelState extends ConsumerState<_MediaPanel> {
  int _tab = 0;
  // 评论懒加载：IndexedStack 会预构建全部子项，没点开过评论 tab 前
  // 用占位代替 _CommentsView，进播放页不发评论请求；首次点开后
  // 常驻 stack，切 tab 不重载。
  bool _commentsVisited = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget chip(String label, int index) {
      final selected = _tab == index;
      return GestureDetector(
        onTap: () => setState(() {
          _tab = index;
          if (index == 1) _commentsVisited = true;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.5),
            ),
            color: selected
                ? scheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8, top: 2),
          child: Row(
            children: [
              chip('歌词', 0),
              const SizedBox(width: 8),
              chip('评论', 1),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _tab,
            children: [
              LyricsView(track: widget.track),
              if (_commentsVisited)
                _CommentsView(track: widget.track, active: _tab == 1)
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

/// 评论分栏：读取 B 站视频评论。只在分栏可见（active）时请求：
/// 切歌时若评论 tab 没打开，不提前拉新歌评论，等用户点开再加载。
class _CommentsView extends ConsumerStatefulWidget {
  final Track track;
  final bool active;
  const _CommentsView({required this.track, required this.active});

  @override
  ConsumerState<_CommentsView> createState() => _CommentsViewState();
}

class _CommentsViewState extends ConsumerState<_CommentsView> {
  Future<List<BiliComment>>? _future;
  String? _loadedTrackId;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant _CommentsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.id != widget.track.id) {
      // 换了歌：旧评论作废；当前可见才立即拉新的，不可见等点开时拉。
      _future = null;
      _loadedTrackId = null;
      if (widget.active) _load();
    } else if (widget.active && _loadedTrackId != widget.track.id) {
      _load();
    }
  }

  void _load() {
    _loadedTrackId = widget.track.id;
    setState(() {
      _future = ref.read(biliSourceProvider).fetchComments(widget.track);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_future == null) {
      // 还没触发加载（分栏不可见）：不显示“没有评论”误导用户。
      return const Glass(
        borderRadius: 28,
        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Glass(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: FutureBuilder<List<BiliComment>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            // 区分“加载失败”和“没有评论”，失败时提供重试。
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('评论加载失败，请检查网络后重试',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _load,
                    child: const Text('重试'),
                  ),
                ],
              ),
            );
          }
          final items = snap.data ?? const <BiliComment>[];
          if (items.isEmpty) {
            return Center(
              child: Text('暂时没有评论',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(8),
            itemCount: items.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
            itemBuilder: (context, i) {
              final c = items[i];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(c.user,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                                color: scheme.primary,
                              )),
                        ),
                        Icon(Icons.thumb_up_alt_outlined,
                            size: 13, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 3),
                        Text('${c.likes}',
                            style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(c.message,
                        style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
