import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import 'ai_gate.dart';
import 'ai_quota_chip.dart';
import 'mood_dj_service.dart';

class MoodDjPage extends ConsumerStatefulWidget {
  const MoodDjPage({super.key});

  @override
  ConsumerState<MoodDjPage> createState() => _MoodDjPageState();
}

class _MoodDjPageState extends ConsumerState<MoodDjPage> {
  final TextEditingController _noteController = TextEditingController();
  String _mood = MoodDjService.moodLabels.first;
  MoodPlaylist? _playlist;
  bool _loading = false;
  String? _error;
  int _quotaTick = 0;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_loading) return;
    final ok = await ensureAiReady(context, ref);
    if (!ok || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final playlist = await ref.read(moodDjServiceProvider).generate(
            mood: _mood,
            note: _noteController.text,
          );
      if (!mounted) return;
      setState(() {
        _playlist = playlist;
        _loading = false;
        _quotaTick++;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
        _quotaTick++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playlist = _playlist;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Row(
                    children: [
                      Glass(
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        onTap: () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Center(
                          child: Text('情绪音乐师',
                              style: Theme.of(context).textTheme.titleLarge),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
                    children: [
                      Text(
                        '选一个此刻的心情，AI 会从 B 站音乐里为你挑一组歌。',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.55,
                            ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 10,
                        children: [
                          for (final mood in MoodDjService.moodLabels)
                            _MoodChip(
                              label: mood,
                              selected: _mood == mood,
                              onTap: _loading
                                  ? null
                                  : () => setState(() => _mood = mood),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                        child: TextField(
                          controller: _noteController,
                          enabled: !_loading,
                          maxLines: 2,
                          minLines: 1,
                          decoration: const InputDecoration(
                            hintText: '补充一句（可选），比如：刚考完试，有点累',
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 50,
                        child: FilledButton.icon(
                          onPressed: _loading ? null : _generate,
                          icon: _loading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.queue_music_rounded),
                          label: Text(_loading ? '正在为你选歌…' : '让 AI 为我选歌'),
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            _error!,
                            style: TextStyle(color: scheme.error, fontSize: 13),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AiQuotaChip(tick: _quotaTick),
                      ),
                      if (playlist != null) ...[
                        const SizedBox(height: 22),
                        _PlaylistHeader(
                          playlist: playlist,
                          onPlay: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .playTracks(playlist.tracks, 0);
                          },
                          onRegenerate: _loading ? null : _generate,
                        ),
                        const SizedBox(height: 12),
                        Glass(
                          borderRadius: 26,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            children: [
                              for (var i = 0; i < playlist.tracks.length; i++) ...[
                                _MoodTrackRow(
                                  index: i,
                                  track: playlist.tracks[i],
                                  onTap: () {
                                    ref
                                        .read(playerControllerProvider.notifier)
                                        .playTracks(playlist.tracks, i);
                                  },
                                ),
                                if (i != playlist.tracks.length - 1)
                                  Divider(
                                    height: 1,
                                    indent: 70,
                                    endIndent: 14,
                                    color: scheme.onSurface.withValues(alpha: 0.06),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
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

class _MoodChip extends StatefulWidget {
  const _MoodChip({required this.label, required this.selected, this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_MoodChip> createState() => _MoodChipState();
}

class _MoodChipState extends State<_MoodChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapUp: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = false),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _pressed = false),
      onTap: widget.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onTap!();
            },
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withValues(alpha: 0.10)
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(21),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.7),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistHeader extends StatelessWidget {
  const _PlaylistHeader({
    required this.playlist,
    required this.onPlay,
    this.onRegenerate,
  });

  final MoodPlaylist playlist;
  final VoidCallback onPlay;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(playlist.title, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(
            playlist.description,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.6,
                ),
          ),
          if (!playlist.aiUsed) ...[
            const SizedBox(height: 8),
            Text(
              playlist.fallbackNotice ??
                  'AI 暂未响应，已按搜索结果为你生成这组歌。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              FilledButton.icon(
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text('播放全部 · ${playlist.tracks.length} 首'),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: onRegenerate,
                child: const Text('换一批'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoodTrackRow extends StatelessWidget {
  const _MoodTrackRow({
    required this.index,
    required this.track,
    required this.onTap,
  });

  final int index;
  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 44,
                height: 44,
                child: track.coverUrl == null
                    ? Container(
                        color: scheme.primaryContainer,
                        child: Icon(Icons.music_note_rounded,
                            size: 20, color: scheme.onPrimaryContainer),
                      )
                    : Image.network(
                        track.coverUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: scheme.primaryContainer,
                          child: Icon(Icons.music_note_rounded,
                              size: 20, color: scheme.onPrimaryContainer),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist.isEmpty ? '未知歌手' : track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_arrow_rounded, size: 20, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
