import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Material 3 Expressive 表面卡片（保留旧类名，内部为 tonal 表面 +
/// 原生水波纹 + 轻触反馈）。
///
/// 参数语义（全部生效）：
/// - [blur] > 0 时对卡片背后的内容做真实毛玻璃模糊；默认 0 不模糊，
///   需要模糊的调用方显式传值（避免每张卡都付 BackdropFilter 成本）。
/// - [opacity] 为表面颜色的不透明度，默认 0.95。
/// - [border] 自定义边框，[boxShadow] 自定义阴影。
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius = 28,
    this.blur = 0,
    this.opacity,
    this.onTap,
    this.onLongPress,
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
  final VoidCallback? onLongPress;
  final double? width;
  final double? height;
  final BoxBorder? border;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(borderRadius);
    // Border 类型直接取其边作为 Material 描边；其他 BoxBorder
    // （如 BorderDirectional）在外层用 DecoratedBox 绘制。
    final customBorder = border;
    final side = customBorder is Border
        ? customBorder.top
        : BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55));

    Widget surface = Material(
      // 显式要求模糊时默认降低表面不透明度，否则毛玻璃看不出来。
      color: scheme.surfaceContainerLow.withValues(
          alpha: (opacity ?? (blur > 0 ? 0.6 : 0.95)).clamp(0.0, 1.0)),
      shape: RoundedRectangleBorder(borderRadius: radius, side: side),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onTap!();
              },
        onLongPress: onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onLongPress!();
              },
        splashColor: scheme.primary.withValues(alpha: 0.12),
        highlightColor: scheme.primary.withValues(alpha: 0.05),
        child: Container(
          width: width,
          height: height,
          padding: padding,
          child: child,
        ),
      ),
    );

    if (customBorder != null && customBorder is! Border) {
      surface = DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, border: customBorder),
        child: surface,
      );
    }

    if (blur > 0) {
      surface = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: surface,
        ),
      );
    }

    if (boxShadow != null && boxShadow!.isNotEmpty) {
      surface = DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: boxShadow),
        child: surface,
      );
    }

    return surface;
  }
}
