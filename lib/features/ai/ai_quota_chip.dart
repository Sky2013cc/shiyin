import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../state/providers.dart';

/// 显示今日 AI 点数余额；tick 变化时重新拉取。
class AiQuotaChip extends ConsumerStatefulWidget {
  const AiQuotaChip({super.key, this.tick = 0});

  final int tick;

  @override
  ConsumerState<AiQuotaChip> createState() => _AiQuotaChipState();
}

class _AiQuotaChipState extends ConsumerState<AiQuotaChip> {
  AiQuota? _quota;
  bool _loading = true;
  bool _hasKey = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AiQuotaChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tick != widget.tick) _load();
  }

  Future<void> _load() async {
    final ai = ref.read(aiServiceProvider);
    await ai.restore();
    if (!mounted) return;
    if (!ai.hasKey) {
      setState(() {
        _hasKey = false;
        _loading = false;
      });
      return;
    }
    _hasKey = true;
    try {
      final quota = await ai.fetchQuota();
      if (!mounted) return;
      setState(() {
        _quota = quota;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quota = ai.lastQuota;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasKey && !_loading) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final quota = _quota;
    final String label;
    if (quota == null) {
      label = _loading ? '读取今日 AI 点数…' : '今日 AI 点数暂不可用';
    } else if (quota.unlimited) {
      label = '今日 AI 点数不限';
    } else {
      label = '今日剩余 ${quota.remaining.toStringAsFixed(2)} / ${quota.limit.toStringAsFixed(0)} 点';
    }
    return Tooltip(
      message: quota == null
          ? '每日 100 点'
          : '每日 ${quota.limit.toStringAsFixed(0)} 点 · '
              '输入 ${quota.inputPerMillion.toStringAsFixed(0)} 点/百万 token · '
              '输出 ${quota.outputPerMillion.toStringAsFixed(0)} 点/百万 token · '
              '缓存 ${quota.cachedPerMillion.toStringAsFixed(0)} 点/百万 token',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bolt_rounded, size: 15, color: scheme.primary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
