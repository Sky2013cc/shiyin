import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../source/bilibili/bili_auth.dart';
import '../../state/providers.dart';
import '../../state/session_controller.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  Timer? _timer;
  BiliQrCode? _qr;
  String _status = '正在生成二维码...';
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _loadQr();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  Future<void> _loadQr() async {
    try {
      final qr = await ref.read(biliAuthProvider).generateQrCode();
      if (!mounted) return;
      setState(() {
        _qr = qr;
        _status = '请用哔哩哔哩 App 扫码登录';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = '生成二维码失败：$error');
    }
  }

  Future<void> _poll() async {
    final qr = _qr;
    if (qr == null || _polling) return;
    _polling = true;
    try {
      final result = await ref.read(biliAuthProvider).pollQrCode(qr.key);
      if (!mounted) return;
      if (result.code == 0 && result.session != null) {
        await ref.read(sessionControllerProvider.notifier).save(result.session!);
        if (!mounted) return;
        _timer?.cancel();
        Navigator.of(context).pop();
      } else if (result.code == 86090) {
        setState(() => _status = '已扫码，请在手机上确认登录');
      } else if (result.code == 86138) {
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
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final qr = _qr;
    return Scaffold(
      appBar: AppBar(title: const Text('扫码登录')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (qr != null)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: QrImageView(
                    data: qr.url,
                    size: 220,
                    backgroundColor: Colors.white,
                  ),
                )
              else
                const SizedBox(
                  width: 220,
                  height: 220,
                  child: Center(child: CircularProgressIndicator()),
                ),
              const SizedBox(height: 18),
              Text(_status, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                'Cookie 只保存在本机，用于同步收藏夹与获取音频流',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
