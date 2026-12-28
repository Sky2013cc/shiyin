import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../ai/ai_tuning_model.dart';
import '../../core/models/track.dart';
import '../../state/player_controller.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../effects/effects_controller.dart';
import 'ai_quota_chip.dart';

class AiTuningPage extends ConsumerStatefulWidget {
  const AiTuningPage({super.key, required this.track});

  final Track track;

  @override
  ConsumerState<AiTuningPage> createState() => _AiTuningPageState();
}

class _AiTuningPageState extends ConsumerState<AiTuningPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orb;
  late Future<AiTuning> _future;
  int _quotaTick = 0;

  @override
  void initState() {
    super.initState();
    _orb = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _future = _analyze();
  }

  @override
  void dispose() {
    _orb.dispose();
    super.dispose();
  }

  Future<AiTuning> _analyze({bool force = false}) async {
    try {
      return await ref
          .read(aiTuningServiceProvider)
          .analyze(widget.track, force: force);
    } finally {
      if (mounted) setState(() => _quotaTick++);
    }
  }

  Future<void> _apply(AiTuning tuning) async {
    await ref.read(effectsControllerProvider.notifier).applyAiTuning(tuning);
    await ref
        .read(playerControllerProvider.notifier)
        .applyEffectFilter(AfFilterBus.current);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已应用「${tuning.keyword}」调音')),
    );
  }

  Future<void> _cancel() async {
    await ref.read(effectsControllerProvider.notifier).clearAiTuning();
    await ref
        .read(playerControllerProvider.notifier)
        .applyEffectFilter(AfFilterBus.current);
  }

  /// 当前展示的调音是否就是正在生效的那套。重新分析得到新结果时，
  /// 旧调音仍在生效但内容不同，不能再把按钮锁成「取消使用」，
  /// 否则新结果永远应用不上。
  bool _isApplied(AiTuning tuning) {
    final effects = ref.read(effectsControllerProvider);
    final current = effects.aiTuning;
    if (!effects.isAi || current == null) return false;
    if (current.trackId != tuning.trackId) return false;
    if (current.keyword != tuning.keyword ||
        current.stereo != tuning.stereo ||
        current.echo != tuning.echo ||
        current.gains.length != tuning.gains.length) {
      return false;
    }
    for (var i = 0; i < current.gains.length; i++) {
      if (current.gains[i] != tuning.gains[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // watch 保证应用/取消后按钮状态刷新；是否已应用在拿到调音结果后
    // 按内容比对（见 _isApplied），不能只看 trackId。
    ref.watch(effectsControllerProvider);
    final amber = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFFC978)
        : const Color(0xFFB36A1E);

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
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text('AI调音大师',
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(width: 6),
                            Text(
                              'master',
                              style: TextStyle(
                                fontSize: 13,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w700,
                                color: amber.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: FutureBuilder<AiTuning>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return _buildLoading(context, amber);
                      }
                      if (snapshot.hasError) {
                        return _buildError(context, snapshot.error);
                      }
                      final tuning = snapshot.data!;
                      final applied = _isApplied(tuning);
                      final effects = ref.read(effectsControllerProvider);
                      return _buildResult(
                        context,
                        scheme,
                        amber,
                        tuning,
                        applied: applied,
                        // 同一首歌已有另一套调音在生效（重新分析的新结果）
                        replacing: !applied &&
                            effects.isAi &&
                            effects.aiTuning?.trackId == widget.track.id,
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

  Widget _buildOrb({required Color amber, double size = 132}) {
    return AnimatedBuilder(
      animation: _orb,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_orb.value);
        final scale = 1.0 + 0.035 * math.sin(t * math.pi);
        return Transform.scale(scale: scale, child: child);
      },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.25, -0.3),
            radius: 0.95,
            colors: [
              const Color(0xFFFFF0C9),
              const Color(0xFFF3BC5E),
              amber,
              const Color(0xFF6E3E0C),
            ],
            stops: const [0.0, 0.35, 0.72, 1.0],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE8A23C).withValues(alpha: 0.42),
              blurRadius: 46,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Center(
          child: Container(
            width: size * 0.46,
            height: size * 0.46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.55),
                  Colors.white.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(BuildContext context, Color amber) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildOrb(amber: amber),
          const SizedBox(height: 26),
          Text('AI 正在分析这首歌…',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '正在匹配均衡器与声场参数',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, Object? error) {
    final scheme = Theme.of(context).colorScheme;
    final message = error is AiException ? error.message : '分析失败，请重试';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 46),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => setState(() {
                _future = _analyze(force: true);
              }),
              child: const Text('重新分析'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('返回', style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(
    BuildContext context,
    ColorScheme scheme,
    Color amber,
    AiTuning tuning, {
    required bool applied,
    bool replacing = false,
  }) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              const SizedBox(height: 4),
              Center(child: _buildOrb(amber: amber)),
              const SizedBox(height: 18),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 46,
                      height: 46,
                      child: widget.track.coverUrl == null
                          ? Container(
                              color: scheme.primaryContainer,
                              child: Icon(Icons.music_note_rounded,
                                  color: scheme.onPrimaryContainer),
                            )
                          : Image.network(
                              widget.track.coverUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: scheme.primaryContainer,
                                child: Icon(Icons.music_note_rounded,
                                    color: scheme.onPrimaryContainer),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(widget.track.artist,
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
              const SizedBox(height: 22),
              Text(
                '大师调音关键词',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                tuning.keyword,
                style: TextStyle(
                  fontSize: 40,
                  height: 1.15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: amber,
                ),
              ),
              if (tuning.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  tuning.description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        height: 1.65,
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
              const SizedBox(height: 18),
              Glass(
                borderRadius: 26,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('EQ 曲线',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurfaceVariant,
                              )),
                        ),
                        _LegendDot(color: scheme.onSurfaceVariant.withValues(alpha: 0.5), label: '原声'),
                        const SizedBox(width: 10),
                        _LegendDot(color: amber, label: '调整后'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 132,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _EqCurvePainter(
                          gains: tuning.gains,
                          tunedColor: amber,
                          baseColor: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                          gridColor: scheme.onSurface.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final band in kEqBands)
                          Text(
                            band >= 1000
                                ? '${band ~/ 1000}k'
                                : '$band',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '声场 ${tuning.stereo.toStringAsFixed(2)}x'
                      '${tuning.echo ? ' · 空间残响' : ''}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AiQuotaChip(tick: _quotaTick),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                height: 50,
                child: applied
                    ? OutlinedButton(
                        onPressed: _cancel,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          side: BorderSide(color: scheme.outlineVariant),
                        ),
                        child: const Text('取消使用'),
                      )
                    : FilledButton(
                        onPressed: () => _apply(tuning),
                        child: Text(replacing ? '使用新调音（替换当前）' : '使用此调音'),
                      ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _future = _analyze(force: true);
                }),
                child: const Text('重新分析'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  _EqCurvePainter({
    required this.gains,
    required this.tunedColor,
    required this.baseColor,
    required this.gridColor,
  });

  final List<int> gains;
  final Color tunedColor;
  final Color baseColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 6.0;
    const padY = 8.0;
    final w = size.width - padX * 2;
    final h = size.height - padY * 2;
    if (w <= 0 || h <= 0) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final level in const [12, 0, -12]) {
      final y = padY + h * (1 - (level + 12) / 24);
      canvas.drawLine(Offset(padX, y), Offset(padX + w, y), gridPaint);
    }

    // 原声：0 dB 平线
    final basePaint = Paint()
      ..color = baseColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final midY = padY + h * 0.5;
    canvas.drawLine(Offset(padX, midY), Offset(padX + w, midY), basePaint);

    final count = kEqBands.length;
    final points = <Offset>[];
    for (var i = 0; i < count; i++) {
      final g = i < gains.length ? gains[i].clamp(-12, 12) : 0;
      final x = padX + w * (i / (count - 1));
      final y = padY + h * (1 - (g + 12) / 24);
      points.add(Offset(x, y));
    }
    final path = _smoothPath(points);

    final fillPath = Path.from(path)
      ..lineTo(points.last.dx, padY + h)
      ..lineTo(points.first.dx, padY + h)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          tunedColor.withValues(alpha: 0.22),
          tunedColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = tunedColor
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, strokePaint);

    final dotPaint = Paint()..color = tunedColor;
    for (final p in points) {
      canvas.drawCircle(p, 3.0, dotPaint);
    }
  }

  Path _smoothPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i == 0 ? pts[i] : pts[i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : pts[i + 1];
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _EqCurvePainter oldDelegate) {
    return oldDelegate.gains != gains ||
        oldDelegate.tunedColor != tunedColor ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.gridColor != gridColor;
  }
}
