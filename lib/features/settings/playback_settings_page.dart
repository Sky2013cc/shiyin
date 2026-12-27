import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/player_controller.dart';
import '../../state/playback_settings.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../effects/effects_controller.dart';
import '../library/netease_import_page.dart';
import '../player/native_bridge.dart';
import 'storage_page.dart';

/// 播放与设备设置（0.9.0）：外部设备 / 显示 / 播放与下载 / 存储 / 实验性。
class PlaybackSettingsPage extends ConsumerWidget {
  const PlaybackSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final s = ref.watch(playbackSettingsProvider);
    final ctrl = ref.read(playbackSettingsProvider.notifier);

    Future<void> applyNormalize(bool v) async {
      await ctrl.setNormalizeVolume(v);
      try {
        await ref
            .read(playerControllerProvider.notifier)
            .applyEffectFilter(AfFilterBus.current);
      } catch (_) {}
    }

    Future<void> toggleDesktopLyrics(bool v) async {
      if (v) {
        final ok = await NativeBridge.requestOverlayPermission();
        if (!ok) {
          final granted = await NativeBridge.hasOverlayPermission();
          if (!granted) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('请在系统设置里允许「显示在其他应用上层」后再开启')),
              );
            }
            return;
          }
        }
        await ctrl.setDesktopLyrics(true);
        await NativeBridge.setLyricOverlay(enabled: true, text: '♪ 拾音', playing: false);
      } else {
        await ctrl.setDesktopLyrics(false);
        await NativeBridge.setLyricOverlay(enabled: false);
      }
    }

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
                          child: Text('播放与设备', style: Theme.of(context).textTheme.titleLarge),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                    children: [
                      _title(context, '外部设备'),
                      _card(context, [
                        _sw(
                          context,
                          '拔出耳机 / 断开蓝牙自动暂停',
                          '蓝牙耳机、有线线控断开时自动暂停播放',
                          s.externalAutoPause,
                          ctrl.setExternalAutoPause,
                        ),
                        _sw(
                          context,
                          '被其他音频打断时暂停',
                          '来电、语音消息等占用音频焦点时暂停，结束后恢复',
                          s.externalAudioFocus,
                          ctrl.setExternalAudioFocus,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
                          child: Text(
                            '蓝牙耳机 / 线控的播放、暂停、上下曲由系统媒体控制统一接管',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      _title(context, '显示'),
                      _card(context, [
                        _sw(
                          context,
                          '播放页常亮',
                          '停留在播放页时保持屏幕点亮',
                          s.keepAwake,
                          ctrl.setKeepAwake,
                        ),
                        _sw(
                          context,
                          '桌面歌词',
                          '悬浮在桌面/其他应用上方显示当前歌词（需要悬浮窗权限）',
                          s.desktopLyrics,
                          toggleDesktopLyrics,
                        ),
                      ]),
                      const SizedBox(height: 16),
                      _title(context, '播放与下载'),
                      _card(context, [
                        _sw(
                          context,
                          '允许移动网络播放',
                          '忽略移动网络下继续播放在线音乐的提示，直接用流量播放',
                          s.allowCellular,
                          ctrl.setAllowCellular,
                        ),
                        if (!Platform.isAndroid)
                          _sw(
                            context,
                            '音量均衡',
                            '自动拉平大小声，防止一会儿震耳一会儿听不清',
                            s.normalizeVolume,
                            applyNormalize,
                          ),
                        _sw(
                          context,
                          '淡入淡出',
                          '播放开始淡入、暂停时淡出，切歌不突兀',
                          s.fadeInOut,
                          ctrl.setFadeInOut,
                        ),
                        _sw(
                          context,
                          '边听边存（仅常听歌曲）',
                          '同一首歌播放满 3 次后自动缓存到本地，下次离线也能听',
                          s.autoCacheFrequent,
                          ctrl.setAutoCacheFrequent,
                        ),
                        _sw(
                          context,
                          '后台播放保护',
                          '保持前台播放服务；建议同时把拾音加入电池优化白名单',
                          s.backgroundProtect,
                          ctrl.setBackgroundProtect,
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await NativeBridge.requestIgnoreBatteryOptimization();
                              },
                              icon: const Icon(Icons.battery_saver_rounded, size: 18),
                              label: const Text('关闭电池优化（防止后台被杀）'),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      _title(context, '存储空间'),
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.all(14),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const StoragePage()),
                          );
                        },
                        child: Row(
                          children: [
                            _iconBox(context, Icons.sd_storage_rounded),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('管理占用的空间', style: TextStyle(fontWeight: FontWeight.w800)),
                                  SizedBox(height: 2),
                                  Text('缓存 / 下载 / 封面歌词占用与清理', style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _title(context, '实验性功能'),
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.all(14),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const NeteaseImportPage()),
                          );
                        },
                        child: Row(
                          children: [
                            _iconBox(context, Icons.cloud_download_rounded),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('从网易云音乐导入', style: TextStyle(fontWeight: FontWeight.w800)),
                                  SizedBox(height: 2),
                                  Text('扫码登录 · 选歌单 · 自动在 B 站搜索并导入本地歌单', style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    );
  }

  Widget _card(BuildContext context, List<Widget> children) {
    return Glass(
      borderRadius: 26,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _sw(BuildContext context, String title, String subtitle, bool value,
      Future<void> Function(bool) onChanged) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      subtitle: Text(
        subtitle,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
      value: value,
      onChanged: (v) {
        onChanged(v);
      },
    );
  }

  Widget _iconBox(BuildContext context, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: scheme.primaryContainer,
      ),
      child: Icon(icon, color: scheme.onPrimaryContainer),
    );
  }
}
