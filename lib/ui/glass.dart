import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius = 28,
    this.blur = 18,
    this.opacity,
    this.onTap,
    this.width,
    this.height,
    this.border,
    this.boxShadow,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double blur;
  final double? opacity;
  final VoidCallback? onTap;
  final double? width;
  final double? height;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final alpha = opacity ?? (dark ? 1.0 : 1.0);
    final top = Colors.white.withValues(alpha: (dark ? 0.13 : 0.62) * alpha);
    final bottom = Colors.white.withValues(alpha: (dark ? 0.04 : 0.30) * alpha);
    Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          width: width,
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [top, bottom],
            ),
            border: border ??
                Border.all(
                  color: Colors.white.withValues(alpha: dark ? 0.16 : 0.65),
                  width: 1.2,
                ),
            boxShadow: boxShadow,
          ),
          child: child,
        ),
      ),
    );
    if (onTap != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      );
    }
    return content;
  }
}
