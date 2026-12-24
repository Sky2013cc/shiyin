import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../ai/ai_gate.dart';
import '../ai/ai_tuning_page.dart';
import 'effects_controller.dart';

class EffectsPage extends ConsumerWidget {
  const EffectsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(effectsControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(effectsControllerProvider.notifier);
    final currentName = state.displayName;
    final currentTrack = ref.watch(playerControllerProvider.select((p) => p.currentTrack));

    Future<void> applySelection(Future<void> Function() action) async {
      HapticFeedback.lightImpact();
      await action();
      await ref.read(playerControllerProvider.notifier).applyEffectFilter(AfFilterBus.current);
    }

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
                          child: Text('音效', style: Theme.of(context).textTheme.titleLarge),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                    children: [
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: state.presetId == 'off' ? scheme.outline : scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '正在使用：${state.presetId == 'off' ? '原声（无音效）' : currentName}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (state.presetId != 'off')
                              TextButton(
                                onPressed: () => applySelection(() => controller.selectPreset('off')),
                                child: const Text('关闭'),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _EffectCard(
                        name: 'AI 调音大师',
                        tag: 'AI',
                        description: state.isAi
                            ? '正在使用：${state.aiTuning!.keyword} · ${state.aiTuning!.trackTitle}'
                            : '让大模型分析当前歌曲，定制专属均衡器与声场',
                        active: false,
                        onPressed: () async {
                          final track = currentTrack;
                          if (track == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('先播放一首歌，再让 AI 调音')),
                            );
                            return;
                          }
                          final ok = await ensureAiReady(context, ref);
                          if (!ok || !context.mounted) return;
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AiTuningPage(track: track),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      Text('推荐音效', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        '精心调配特色音效，带来新鲜听感（基于内置音频滤镜实时处理）',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 12),
                      for (final preset in kSoundEffectPresets)
                        if (preset.id != 'off')
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _EffectCard(
                              name: preset.name,
                              tag: preset.tag,
                              description: preset.description,
                              active: state.presetId == preset.id,
                              onPressed: () => applySelection(() => controller.togglePreset(preset.id)),
                            ),
                          ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _EffectCard(
                          name: '自定义均衡器',
                          tag: '10 段',
                          description: '31Hz~16kHz 自由调节，打造你自己的声音',
                          active: state.isCustom,
                          onPressed: () async {
                            final applied = await showModalBottomSheet<bool>(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => CustomEqSheet(initialGains: state.customGains),
                            );
                            if (applied == true) {
                              await ref.read(playerControllerProvider.notifier).applyEffectFilter(AfFilterBus.current);
                            }
                          },
                        ),
                      ),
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

class _EffectCard extends StatelessWidget {
  const _EffectCard({
    required this.name,
    required this.tag,
    required this.description,
    required this.active,
    required this.onPressed,
  });

  final String name;
  final String tag;
  final String description;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: 26,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                    if (tag.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(tag,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            )),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (active)
            OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                shape: const StadiumBorder(),
                side: BorderSide(color: scheme.outlineVariant),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              child: const Text('取消使用'),
            )
          else
            FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: const Text('使用'),
            ),
        ],
      ),
    );
  }
}

class CustomEqSheet extends ConsumerStatefulWidget {
  const CustomEqSheet({super.key, required this.initialGains});
  final List<int> initialGains;

  @override
  ConsumerState<CustomEqSheet> createState() => _CustomEqSheetState();
}

class _CustomEqSheetState extends ConsumerState<CustomEqSheet> {
  late List<int> _gains;

  @override
  void initState() {
    super.initState();
    _gains = List<int>.from(widget.initialGains);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 12,
          right: 12,
          bottom: MediaQuery.of(context).viewInsets.bottom + 8,
        ),
        child: Glass(
          borderRadius: 32,
          blur: 28,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.62,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('自定义均衡器', style: Theme.of(context).textTheme.titleLarge),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _gains = List<int>.filled(kEqBands.length, 0)),
                      child: const Text('重置'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: ListView.builder(
                    itemCount: kEqBands.length,
                    itemBuilder: (context, index) {
                      final gain = _gains[index];
                      final label = kEqBands[index] >= 1000
                          ? '${(kEqBands[index] / 1000).toStringAsFixed(kEqBands[index] % 1000 == 0 ? 0 : 1)}k'
                          : '${kEqBands[index]}';
                      return Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurfaceVariant,
                                )),
                          ),
                          Expanded(
                            child: Slider(
                              value: gain.toDouble(),
                              min: -12,
                              max: 12,
                              divisions: 24,
                              onChanged: (value) {
                                setState(() {
                                  _gains[index] = value.round();
                                });
                              },
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              gain > 0 ? '+$gain dB' : '$gain dB',
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 6),
                FilledButton(
                  onPressed: () async {
                    await ref.read(effectsControllerProvider.notifier).setCustomGains(_gains);
                    if (context.mounted) Navigator.of(context).pop(true);
                  },
                  child: const Text('应用自定义音效'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
