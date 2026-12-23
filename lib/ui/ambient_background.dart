import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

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
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _AmbientPainter(t: _controller.value, dark: dark),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter({required this.t, required this.dark});
  final double t;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgColors = dark
        ? const [Color(0xFF080A11), Color(0xFF11142B), Color(0xFF0B1A24)]
        : const [Color(0xFFF7F3FF), Color(0xFFEAF4FF), Color(0xFFFFF2F8)];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: bgColors,
        ).createShader(rect),
    );

    final blobs = <List<double>>[
      [0.28, 0.22, 0.55, 0.0, 0x7C5CFF],
      [0.78, 0.20, 0.45, 1.7, 0xFF7AB6],
      [0.55, 0.78, 0.50, 3.1, 0x4FD1FF],
      [0.12, 0.85, 0.36, 4.4, 0xFFC46B],
    ];
    for (final blob in blobs) {
      final phase = t * math.pi * 2 + blob[3];
      final cx = (blob[0] + math.sin(phase) * 0.05) * size.width;
      final cy = (blob[1] + math.cos(phase * 0.8) * 0.05) * size.height;
      final radius = blob[2] * size.width * 0.55;
      final color = Color(0xFF000000 | blob[4].toInt());
      final paint = Paint()
        ..color = color.withValues(alpha: dark ? 0.32 : 0.26)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, size.width * 0.22);
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }

    final rnd = math.Random(7);
    final particle = Paint()..color = Colors.white.withValues(alpha: dark ? 0.22 : 0.5);
    for (var i = 0; i < 26; i++) {
      final bx = rnd.nextDouble();
      final by = rnd.nextDouble();
      final speed = 0.015 + rnd.nextDouble() * 0.03;
      final y = (by + t * speed) % 1.0;
      final x = (bx + math.sin((y + bx) * math.pi * 4) * 0.015) % 1.0;
      final r = 0.8 + rnd.nextDouble() * 1.8;
      canvas.drawCircle(Offset(x * size.width, y * size.height), r, particle);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.dark != dark;
}
