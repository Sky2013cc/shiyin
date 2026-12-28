import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/ai_service.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';

class AiTermsPage extends ConsumerStatefulWidget {
  const AiTermsPage({super.key, this.initialTerms, this.forceRead = false});

  final AiTerms? initialTerms;

  /// 从设置进入查看时为 true：即使已经同意，也强制展示条款全文。
  final bool forceRead;

  @override
  ConsumerState<AiTermsPage> createState() => _AiTermsPageState();
}

class _AiTermsPageState extends ConsumerState<AiTermsPage> {
  final ScrollController _scrollController = ScrollController();

  AiTerms? _terms;
  bool _loading = true;
  String? _loadError;
  bool _readToEnd = false;
  bool _agreed = false;
  bool _submitting = false;
  String? _submitError;
  bool _alreadyReady = false;
  bool _keyInvalid = false;
  bool _reregisterMode = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_readToEnd || !_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0 || pos.pixels >= pos.maxScrollExtent - 24) {
      setState(() => _readToEnd = true);
    }
  }

  Future<void> _load() async {
    final ai = ref.read(aiServiceProvider);
    await ai.restore();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final provided = widget.initialTerms;
    if (provided != null) {
      _applyTerms(provided);
      return;
    }
    try {
      final terms = await ai.fetchTerms();
      if (!mounted) return;
      _applyTerms(terms);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e is AiException ? e.message : e.toString();
      });
    }
  }

  void _applyTerms(AiTerms terms) {
    final ai = ref.read(aiServiceProvider);
    setState(() {
      _terms = terms;
      _loading = false;
      _alreadyReady = ai.isReadyFor(terms.version);
      _keyInvalid = ai.keyInvalid;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scrollController.hasClients &&
          _scrollController.position.maxScrollExtent <= 16) {
        setState(() => _readToEnd = true);
      }
    });
  }

  Future<void> _submit() async {
    final terms = _terms;
    if (terms == null || _submitting) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      await ref.read(aiServiceProvider).acceptTerms(terms);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e is AiException ? e.message : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final terms = _terms;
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
                          child: Text(
                            terms?.title ?? 'AI 服务使用要求',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(child: _buildBody(context, scheme)),
                if (terms != null) _buildBottomBar(context, scheme, terms),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 44),
              const SizedBox(height: 12),
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              FilledButton(onPressed: _load, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final terms = _terms!;
    final ai = ref.read(aiServiceProvider);
    final showStatus = (_alreadyReady && widget.forceRead) || _keyInvalid;
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
      children: [
        if (showStatus)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Glass(
              borderRadius: 22,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: scheme.primaryContainer,
                    ),
                    child: Icon(
                        _keyInvalid
                            ? Icons.key_off_outlined
                            : Icons.verified_user_outlined,
                        color: scheme.onPrimaryContainer,
                        size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            _keyInvalid
                                ? '本地密钥已失效 · 请重新注册'
                                : '已同意当前版本 · AI 密钥已注册',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          _keyInvalid
                              ? '${AiService.model} · 失效密钥已清除 · 阅读到底部后可重新注册'
                              : '${AiService.model} · 密钥 ${ai.maskedKey} · 版本 ${terms.version}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (terms.intro.isNotEmpty) ...[
          Text(
            terms.intro,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.65),
          ),
          const SizedBox(height: 18),
        ],
        for (final section in terms.sections) ...[
          Text(
            section.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          for (final item in section.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7, right: 8),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            height: 1.6,
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
        ],
        if (terms.agreement.isNotEmpty)
          Text(
            terms.agreement,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  height: 1.6,
                  color: scheme.onSurfaceVariant,
                ),
          ),
        const SizedBox(height: 18),
        Center(
          child: Text(
            _readToEnd ? '—— 已阅读到底部 ——' : '—— 请继续向下滑动阅读 ——',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
          ),
        ),
        if (terms.updatedAt.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Center(
              child: Text(
                '版本 ${terms.version} · 更新于 ${terms.updatedAt}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBottomBar(BuildContext context, ColorScheme scheme, AiTerms terms) {
    if (_alreadyReady && !_reregisterMode) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                  child: const Text('已阅读，返回'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton.tonal(
                  // 密钥失效/想换新密钥时，不必先去设置里清除再回来。
                  onPressed: () => setState(() {
                    _reregisterMode = true;
                    _agreed = false;
                    _submitError = null;
                  }),
                  child: const Text('重新注册密钥'),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Glass(
        borderRadius: 26,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Checkbox(
                  value: _agreed,
                  onChanged: (_readToEnd && !_submitting)
                      ? (v) => setState(() => _agreed = v == true)
                      : null,
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: (_readToEnd && !_submitting)
                        ? () => setState(() => _agreed = !_agreed)
                        : null,
                    child: Text(
                      _readToEnd ? '我已阅读并同意以上全部使用要求' : '请先滑动阅读到最底部',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _readToEnd
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_submitError != null)
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
                child: Text(
                  _submitError!,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: (_readToEnd && _agreed && !_submitting) ? _submit : null,
                child: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text((_keyInvalid || _reregisterMode)
                        ? '同意并重新注册'
                        : '同意并注册'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '同意后会向服务器注册一个本机专用密钥，保存在设备安全存储中，仅用于 ${AiService.model}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
