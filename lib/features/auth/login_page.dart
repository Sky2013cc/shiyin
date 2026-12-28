import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../source/bilibili/bili_auth.dart';
import '../../state/providers.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  Timer? _timer;
  Timer? _retryTimer;
  BiliQrCode? _qr;
  String _status = '正在生成二维码...';
  bool _polling = false;
  bool _loadingQr = false;
  bool _loadFailed = false;
  int _generation = 0;
  int _loadFailures = 0;

  @override
  void initState() {
    super.initState();
    _loadQr();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _loadQr({bool manual = false}) async {
    if (_loadingQr) return;
    _loadingQr = true;
    _retryTimer?.cancel();
    final generation = _generation;
    if (manual && mounted) {
      setState(() {
        _loadFailed = false;
        _status = '正在生成二维码...';
      });
    }
    try {
      final qr = await ref.read(biliAuthProvider).generateQrCode();
      if (!mounted || generation != _generation) return;
      setState(() {
        _qr = qr;
        _loadFailed = false;
        _loadFailures = 0;
        _status = '请用哔哩哔哩 App 扫码登录';
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      // 生成失败时清空旧二维码：轮询随之停止，不再拿过期 key
      // 每 2 秒同时打轮询 + 生成两个请求；自动重试走退避。
      _loadFailures++;
      final backoffSeconds = _loadFailures >= 4 ? 30 : 5 << (_loadFailures - 1);
      setState(() {
        _qr = null;
        _loadFailed = true;
        _status = '生成二维码失败：$error\n将在 $backoffSeconds 秒后自动重试';
      });
      _retryTimer = Timer(Duration(seconds: backoffSeconds), () {
        if (mounted && generation == _generation) _loadQr();
      });
    } finally {
      _loadingQr = false;
    }
  }

  Future<void> _poll() async {
    final qr = _qr;
    if (qr == null || _polling) return;
    _polling = true;
    final generation = _generation;
    try {
      final result = await ref.read(biliAuthProvider).pollQrCode(qr.key);
      // 用户已退出页面（dispose 递增代次）时，迟到的成功结果
      // 不得保存会话——取消登录就是取消。
      if (!mounted || generation != _generation) return;
      if (result.code == 0 && result.session != null) {
        final saved = await ref
            .read(sessionControllerProvider.notifier)
            .save(result.session!);
        if (!mounted || generation != _generation) return;
        _timer?.cancel();
        _retryTimer?.cancel();
        if (!saved) {
          setState(() {
            _qr = null;
            _loadFailed = true;
            _status = '登录成功，但保存登录状态失败，请重新扫码登录';
          });
          return;
        }
        Navigator.of(context).pop();
      } else if (result.code == 86090) {
        setState(() => _status = '已扫码，请在手机上确认登录');
      } else if (result.code == 86138) {
        // 二维码过期：先清掉旧码再刷新，刷新失败由 _loadQr 退避重试。
        setState(() {
          _qr = null;
          _status = '二维码已过期，正在重新生成...';
        });
        await _loadQr();
      } else if (result.code == 86101) {
        // 等待扫码
      } else {
        setState(() => _status = '登录状态：${result.message}');
      }
    } catch (_) {
      // 网络临时错误，下个周期重试
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final qr = _qr;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
                  child: Row(
                    children: [
                      Glass(
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        onTap: () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: 12),
                      Text('扫码登录', style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Glass(
                        padding: const EdgeInsets.all(26),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (qr != null)
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(26),
                                  boxShadow: [
                                    BoxShadow(
                                      color: scheme.primary.withValues(alpha: 0.18),
                                      blurRadius: 26,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: QrImageView(
                                  data: qr.url,
                                  size: 220,
                                  backgroundColor: Colors.white,
                                ),
                              )
                            else if (_loadFailed)
                              SizedBox(
                                width: 240,
                                height: 240,
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.qr_code_2_rounded,
                                          size: 56,
                                          color: scheme.onSurfaceVariant),
                                      const SizedBox(height: 14),
                                      FilledButton.icon(
                                        onPressed: _loadingQr
                                            ? null
                                            : () => _loadQr(manual: true),
                                        icon: const Icon(Icons.refresh_rounded),
                                        label: const Text('重新生成二维码'),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              const SizedBox(
                                width: 240,
                                height: 240,
                                child: Center(child: CircularProgressIndicator()),
                              ),
                            const SizedBox(height: 18),
                            Text(_status, textAlign: TextAlign.center),
                            const SizedBox(height: 8),
                            Text(
                              'Cookie 只保存在本机，用于同步收藏夹与获取音频流',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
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
