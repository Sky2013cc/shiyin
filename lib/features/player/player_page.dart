import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/lyric.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/glass.dart';
import '../../ui/track_actions.dart';
import '../ai/ai_gate.dart';
import '../ai/ai_tuning_page.dart';
import '../effects/effects_page.dart';
import 'queue_page.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final effects = ref.watch(effectsControllerProvider);
    final track = state.currentTrack;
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
    final qualityLabel = state.qualityLabel.isNotEmpty
        ? state.qualityLabel
        : _prefLabel(qualityPref);
    final maxMs = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds
        : (track.duration?.inMilliseconds ?? 1);
    final posMs = state.position.inMilliseconds.clamp(0, maxMs).toDouble();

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
          child: track.coverUrl == null
              ? Container(
                  color: scheme.primaryContainer,
                  child: Icon(Icons.music_note_rounded,
                      size: 72, color: scheme.onPrimaryContainer),
                )
              : Image.network(
                  track.coverUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: scheme.primaryContainer,
                    child: Icon(Icons.music_note_rounded,
                        size: 72, color: scheme.onPrimaryContainer),
                  ),
                ),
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
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _MiniChip(
              icon: Icons.speed_rounded,
              label: (state.speed == state.speed.roundToDouble()
                      ? state.speed.toInt().toString()
                      : state.speed.toString()) +
                  'x',
              onTap: controller.cycleSpeed,
            ),
            _MiniChip(
              icon: Icons.bedtime_outlined,
              label: state.sleepAt == null
                  ? '睡眠定时'
                  : _sleepLabel(state.sleepAt!),
              onTap: () => _showSleepSheet(context, controller),
            ),
            _MiniChip(
              icon: Icons.auto_fix_high_rounded,
              label: effects.isAi && effects.aiTuning?.trackId == track.id
                  ? 'AI调音 · ${effects.aiTuning!.keyword}'
                  : 'AI调音',
              onTap: () => _openAiTuning(context, ref, track),
            ),
          ],
        ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(state.error!,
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
          Slider(
            value: posMs.toDouble(),
            max: maxMs.toDouble(),
            onChanged: (value) {
              controller.seek(Duration(milliseconds: value.round()));
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmt(state.position),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        )),
                Text(_fmt(Duration(milliseconds: maxMs)),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        )),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: state.shuffle ? scheme.primary : scheme.onSurfaceVariant,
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
                    state.loading
                        ? Icons.hourglass_top_rounded
                        : (state.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                  ),
                  onPressed: state.loading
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
                  state.repeatMode == LoopMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: state.repeatMode == LoopMode.none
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
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Column(
                children: [
                  header,
                  const SizedBox(height: 10),
                  cover(196),
                  const SizedBox(height: 12),
                  titleBlock,
                  const SizedBox(height: 8),
                  controls,
                  const SizedBox(height: 10),
                  Expanded(child: LyricsView(track: track)),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 6, bottom: 8),
                              child: Text('歌词', style: Theme.of(context).textTheme.titleLarge),
                            ),
                            Expanded(child: LyricsView(track: track)),
                          ],
                        ),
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

  static String _sleepLabel(DateTime at) {
    final mins = at.difference(DateTime.now()).inMinutes;
    if (mins <= 0) return '定时中';
    return '定时 ' + mins.toString() + ' 分钟';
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
                            child: Text(mins.toString() + ' 分钟',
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

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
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
    final scheme = Theme.of(context).colorScheme;
    final adjusted = position - Duration(milliseconds: _offsetMs);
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
                      : lyric.source + (_offsetMs != 0
                          ? ' · 偏移 ' + (_offsetMs / 1000).toStringAsFixed(1) + 's'
                          : ''),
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
