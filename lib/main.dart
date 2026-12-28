import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'state/audio_handler.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 全局错误兜底：记录下来而不是让应用无声崩溃/黑屏。
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught error: $error\n$stack');
    return true;
  };

  final mobile = Platform.isAndroid || Platform.isIOS;
  if (mobile) {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ));
    } catch (e) {
      debugPrint('SystemChrome 初始化失败，继续启动: $e');
    }
  }

  // MediaKit 是播放核心，失败时展示可读错误页，而不是黑屏。
  try {
    MediaKit.ensureInitialized();
  } catch (e) {
    runApp(_StartupErrorApp(message: '播放引擎初始化失败：$e'));
    return;
  }

  if (mobile) {
    // audio_service 只支持 Android / iOS；桌面端由 media_kit 直接播放。
    // 失败只影响通知栏/后台控制，降级继续启动。
    try {
      await PlayerAudioService.ensureInitialized();
    } catch (e) {
      debugPrint('音频服务初始化失败，通知栏控制不可用: $e');
    }
  }
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      await windowManager.ensureInitialized();
      const options = WindowOptions(
        size: Size(1180, 780),
        minimumSize: Size(920, 640),
        center: true,
        title: '拾音',
        titleBarStyle: TitleBarStyle.normal,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } catch (e) {
      debugPrint('窗口初始化失败，使用默认窗口继续启动: $e');
    }
  }
  runApp(const ProviderScope(child: ShiyinApp()));
}

/// 关键初始化失败时的错误页，避免用户只看到黑屏。
class _StartupErrorApp extends StatelessWidget {
  const _StartupErrorApp({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '拾音',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 52),
                const SizedBox(height: 16),
                const Text(
                  '拾音启动失败',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 10),
                const Text(
                  '请尝试重启应用；若仍失败，请将以上信息反馈给开发者。',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
