import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class GlassNavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const GlassNavItem(this.icon, this.selectedIcon, this.label);
}

/// Material 3 Expressive 底部胶囊导航：
/// - 点击切换（带轻触反馈）
/// - 可左右拖动导航栏切换卡片，指示器跟手移动
/// - 与 PageView 的滚动位置联动（position 为当前页面的浮点位置）
class GlassNavBar extends StatefulWidget {
  const GlassNavBar({
    super.key,
    required this.index,
    required this.onChanged,
    required this.items,
    this.position,
    this.onDrag,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final List<GlassNavItem> items;
  final ValueListenable<double>? position;

  /// 拖动时实时回调目标页面浮点位置，让 PageView 跟着手指走。
  final ValueChanged<double>? onDrag;

  @override
  State<GlassNavBar> createState() => _GlassNavBarState();
}

class _GlassNavBarState extends State<GlassNavBar> {
  bool _dragging = false;
  double _dragPx = 0;
  double _startPos = 0;

  void _onTap(int i) {
    if (i == widget.index) return;
    HapticFeedback.selectionClick();
    widget.onChanged(i);
  }

  void _finishDrag(double velocity, double itemWidth) {
    final raw = _startPos + _dragPx / itemWidth + (velocity.abs() > 600 ? velocity.sign * 0.35 : 0);
    final target = raw.round().clamp(0, widget.items.length - 1);
    setState(() {
      _dragging = false;
      _dragPx = 0;
    });
    if (target != widget.index) {
      HapticFeedback.selectionClick();
    }
    // 即使回到当前页也要回调，让 PageView 从拖到一半的位置回弹
    widget.onChanged(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(34),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = (constraints.maxWidth - 12) / widget.items.length;

          Widget buildWithBase(double basePos) {
            final maxPos = (widget.items.length - 1).toDouble();
            // 传入 onDrag 时以 PageView 的实时位置为准（跟手），否则用本地拖动量
            final pos = (widget.onDrag != null
                    ? basePos
                    : (_dragging ? _startPos + _dragPx / itemWidth : basePos))
                .clamp(0.0, maxPos);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: (_) {
                setState(() {
                  _dragging = true;
                  _dragPx = 0;
                  _startPos = (widget.position?.value ?? widget.index.toDouble())
                      .toDouble()
                      .clamp(0.0, maxPos);
                });
              },
              onHorizontalDragUpdate: (details) {
                setState(() => _dragPx += details.primaryDelta ?? 0);
                if (widget.onDrag != null) {
                  widget.onDrag!((_startPos + _dragPx / itemWidth).clamp(0.0, maxPos));
                }
              },
              onHorizontalDragEnd: (details) =>
                  _finishDrag(details.primaryVelocity ?? 0, itemWidth),
              onHorizontalDragCancel: () {
                setState(() {
                  _dragging = false;
                  _dragPx = 0;
                });
                widget.onDrag?.call(widget.index.toDouble());
              },
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: _dragging
                        ? Duration.zero
                        : const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    left: 6 + pos * itemWidth,
                    top: 6,
                    bottom: 6,
                    width: itemWidth,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        Expanded(
                          child: Tooltip(
                            message: widget.items[i].label,
                            child: Semantics(
                              button: true,
                              selected: i == widget.index,
                              label: widget.items[i].label,
                              onTap: () => _onTap(i),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _onTap(i),
                                child: ExcludeSemantics(
                                  child: _NavTile(
                                    item: widget.items[i],
                                    selected: i == widget.index,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }

          final listenable = widget.position;
          if (listenable == null) {
            return buildWithBase(widget.index.toDouble());
          }
          return ValueListenableBuilder<double>(
            valueListenable: listenable,
            builder: (context, value, _) => buildWithBase(value),
          );
        },
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.item, required this.selected});

  final GlassNavItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedScale(
          scale: selected ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutBack,
          child: Icon(
            selected ? item.selectedIcon : item.icon,
            size: 23,
            color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 宽屏侧边导航（同样支持上下拖动切换）。
class GlassSideNav extends StatefulWidget {
  const GlassSideNav({
    super.key,
    required this.index,
    required this.onChanged,
    required this.items,
  });

  final int index;
  final ValueChanged<int> onChanged;
  final List<GlassNavItem> items;

  @override
  State<GlassSideNav> createState() => _GlassSideNavState();
}

class _GlassSideNavState extends State<GlassSideNav> {
  static const double _itemHeight = 72;
  bool _dragging = false;
  double _dragPx = 0;
  double _startPos = 0;

  void _onTap(int i) {
    if (i == widget.index) return;
    HapticFeedback.selectionClick();
    widget.onChanged(i);
  }

  void _finishDrag(double velocity) {
    final raw = _startPos + _dragPx / _itemHeight + (velocity.abs() > 600 ? velocity.sign * 0.35 : 0);
    final target = raw.round().clamp(0, widget.items.length - 1);
    setState(() {
      _dragging = false;
      _dragPx = 0;
    });
    if (target != widget.index) {
      HapticFeedback.selectionClick();
      widget.onChanged(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalHeight = 24 + _itemHeight * widget.items.length;
    final pos = (_dragging ? _startPos + _dragPx / _itemHeight : widget.index.toDouble())
        .clamp(0.0, (widget.items.length - 1).toDouble());
    return Container(
      width: 78,
      height: totalHeight,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) {
          setState(() {
            _dragging = true;
            _dragPx = 0;
            _startPos = widget.index.toDouble();
          });
          HapticFeedback.selectionClick();
        },
        onVerticalDragUpdate: (details) {
          setState(() => _dragPx += details.primaryDelta ?? 0);
        },
        onVerticalDragEnd: (details) => _finishDrag(details.primaryVelocity ?? 0),
        onVerticalDragCancel: () => setState(() {
          _dragging = false;
          _dragPx = 0;
        }),
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: _dragging ? Duration.zero : const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              left: 6,
              right: 6,
              top: 12 + pos * _itemHeight,
              height: _itemHeight - 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
            ),
            Column(
              children: [
                const SizedBox(height: 12),
                for (var i = 0; i < widget.items.length; i++)
                  SizedBox(
                    height: _itemHeight,
                    child: Tooltip(
                      message: widget.items[i].label,
                      child: Semantics(
                        button: true,
                        selected: i == widget.index,
                        label: widget.items[i].label,
                        onTap: () => _onTap(i),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _onTap(i),
                          child: ExcludeSemantics(
                            child: _NavTile(
                              item: widget.items[i],
                              selected: i == widget.index,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
