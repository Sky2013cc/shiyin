import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Android 17 风格动态背景：由主题色（Material You）驱动的柔和流动色场。
/// 支持跟随系统动态取色（dynamic_color），无粒子、无毛玻璃。
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 28),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final painter = _FlowPainter(
      scheme: scheme,
      dark: dark,
      t: disableAnimations ? 0.0 : _controller.value,
    );
    return RepaintBoundary(
      child: disableAnimations
          ? CustomPaint(painter: painter, size: Size.infinite)
          : AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _FlowPainter(
                  scheme: scheme,
                  dark: dark,
                  t: _controller.value,
                ),
                size: Size.infinite,
              ),
            ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({required this.scheme, required this.dark, required this.t});

  final ColorScheme scheme;
  final bool dark;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = scheme.surface);

    final maxSide = math.max(size.width, size.height);
    final blobs = <_Blob>[
      _Blob(scheme.primaryContainer, 0.24, 0.16, 0.62, 0.0, dark ? 0.52 : 0.72),
      _Blob(scheme.secondaryContainer, 0.82, 0.28, 0.56, 1.9, dark ? 0.50 : 0.68),
      _Blob(scheme.tertiaryContainer, 0.40, 0.80, 0.62, 3.3, dark ? 0.48 : 0.66),
      _Blob(scheme.primary, 0.86, 0.78, 0.40, 4.5, dark ? 0.22 : 0.14),
      _Blob(scheme.secondary, 0.08, 0.58, 0.36, 5.6, dark ? 0.20 : 0.12),
    ];

    for (final blob in blobs) {
      final phase = t * math.pi * 2 + blob.phase;
      final x = (blob.x +
              math.sin(phase) * 0.085 +
              math.sin(phase * 0.53 + 1.3) * 0.04) *
          size.width;
      final y = (blob.y +
              math.cos(phase * 0.82) * 0.07 +
              math.cos(phase * 0.31 + 0.6) * 0.035) *
          size.height;
      final radius = blob.radius * maxSide;
      final center = Offset(x, y);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            blob.color.withValues(alpha: blob.alpha),
            blob.color.withValues(alpha: blob.alpha * 0.42),
            blob.color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    // 顶部到 底部的轻微 tonal 过渡，让内容区更沉稳
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            scheme.surface.withValues(alpha: dark ? 0.10 : 0.22),
            scheme.surface.withValues(alpha: dark ? 0.55 : 0.38),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _FlowPainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.dark != dark ||
        oldDelegate.scheme != scheme;
  }
}

class _Blob {
  const _Blob(this.color, this.x, this.y, this.radius, this.phase, this.alpha);
  final Color color;
  final double x;
  final double y;
  final double radius;
  final double phase;
  final double alpha;
}
