import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Android 17 风格动态背景：由主题色（Material You）驱动的柔和流动色场。
/// 支持跟随系统动态取色（dynamic_color），无粒子、无毛玻璃。
///
/// 所有实例共用同一个动画时钟（引用计数，第一个实例创建、最后一个
/// 销毁），避免每个页面各跑一个 AnimationController；页面不可见
/// （TickerMode 关闭或路由被盖住）时只画静态一帧，不再逐帧重绘。
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

/// 共享时钟：全局只有一个 AnimationController 在转。
class _AmbientClock {
  static AnimationController? _controller;
  static int _refCount = 0;

  static Animation<double> acquire() {
    _refCount++;
    return _controller ??= AnimationController(
      vsync: const _SharedTickerProvider(),
      duration: const Duration(seconds: 28),
    )..repeat();
  }

  static void release() {
    _refCount--;
    if (_refCount <= 0) {
      _refCount = 0;
      _controller?.dispose();
      _controller = null;
    }
  }
}

class _SharedTickerProvider implements TickerProvider {
  const _SharedTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class _AmbientBackgroundState extends State<AmbientBackground> {
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _animation = _AmbientClock.acquire();
  }

  @override
  void dispose() {
    _AmbientClock.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    // 页面不可见时不逐帧重绘：TickerMode 关闭（离屏路由）或当前
    // 路由被新页面盖住时，只画当前相位的静态一帧。
    final route = ModalRoute.of(context);
    final visible = TickerMode.of(context) && (route?.isCurrent ?? true);
    if (disableAnimations || !visible) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: _FlowPainter(
            scheme: scheme,
            dark: dark,
            t: disableAnimations ? 0.0 : _animation.value,
          ),
          size: Size.infinite,
        ),
      );
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, _) => CustomPaint(
          painter: _FlowPainter(
            scheme: scheme,
            dark: dark,
            t: _animation.value,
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
