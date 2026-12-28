import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/update_controller.dart';
import '../../ui/glass.dart';

/// 启动时静默检查一次更新；有新版就弹更新对话框。
Future<void> maybeAutoCheckUpdate(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(updateControllerProvider.notifier);
  try {
    if (!await controller.autoCheckEnabled()) return;
    final info = await controller.check();
    if (info == null || !context.mounted) return;
    await showUpdateDialog(context, ref);
  } catch (_) {
    // 启动自动检查失败时保持安静
  }
}

/// 更新对话框：显示版本说明、下载进度与安装按钮。
Future<void> showUpdateDialog(BuildContext context, WidgetRef ref) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return Consumer(
        builder: (dialogContext, dialogRef, _) {
          final state = dialogRef.watch(updateControllerProvider);
          final info = state.info;
          final scheme = Theme.of(dialogContext).colorScheme;
          final downloading = state.phase == UpdatePhase.downloading;
          final ready = state.phase == UpdatePhase.ready;
          return AlertDialog(
            title: Text(info == null ? '发现新版本' : '发现新版本 v${info.version}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (info == null)
                    const Text('已是最新版本。')
                  else ...[
                    Text('当前版本 v${state.currentVersion}',
                        style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            )),
                    const SizedBox(height: 8),
                    if ((info.notes ?? '').trim().isNotEmpty)
                      Text(
                        info.notes!,
                        maxLines: 12,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    const SizedBox(height: 12),
                    Text(Platform.isWindows
                        ? 'Windows 版压缩包约 ${(info.size / 1024 / 1024).toStringAsFixed(1)} MB；下载后解压覆盖旧版即可'
                        : '仅下载音频相关新功能与修复；APK 约 ${(info.size / 1024 / 1024).toStringAsFixed(1)} MB'),
                  ],
                  if (downloading || ready) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: downloading ? state.progress : 1,
                        minHeight: 8,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      downloading
                          ? '正在下载 ${(state.progress * 100).toStringAsFixed(0)}%…'
                          : (Platform.isWindows
                              ? '已下载完成，已在资源管理器中定位，解压后替换旧版即可'
                              : '下载完成，请在系统安装界面确认'),
                      style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                  if (state.error != null) ...[
                    const SizedBox(height: 10),
                    Text('${state.error}',
                        style: TextStyle(color: scheme.error, fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              if (info != null && downloading)
                TextButton(
                  onPressed: () => dialogRef
                      .read(updateControllerProvider.notifier)
                      .cancelDownload(),
                  child: const Text('取消下载'),
                ),
              if (info != null && !downloading)
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(ready ? '关闭' : '稍后'),
                ),
              if (info != null && !ready)
                FilledButton.icon(
                  icon: downloading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_rounded, size: 18),
                  label: Text(downloading ? '下载中…' : (Platform.isWindows ? '下载更新包' : '下载并安装')),
                  onPressed: downloading
                      ? null
                      : () async {
                          try {
                            await dialogRef
                                .read(updateControllerProvider.notifier)
                                .downloadAndInstall(info);
                          } catch (e) {
                            if (dialogContext.mounted) {
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(content: Text('更新失败：$e')),
                              );
                            }
                          }
                        },
                ),
            ],
          );
        },
      );
    },
  );
}

/// 设置页里的“检查更新”卡片。
class UpdateCard extends ConsumerStatefulWidget {
  const UpdateCard({super.key});

  @override
  ConsumerState<UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends ConsumerState<UpdateCard> {
  String _version = '';
  bool _autoCheck = true;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ctrl = ref.read(updateControllerProvider.notifier);
    final v = await ctrl.currentVersion();
    final auto = await ctrl.autoCheckEnabled();
    if (!mounted) return;
    setState(() {
      _version = v;
      _autoCheck = auto;
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final info = await ref.read(updateControllerProvider.notifier).check();
      if (!mounted) return;
      setState(() => _checking = false);
      if (info == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已经是最新版本')),
        );
      } else {
        await showUpdateDialog(context, ref);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _checking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('检查更新失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: 26,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('拾音 · Shiyin',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      _version.isEmpty ? '当前版本 —' : '当前版本 v$_version',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: _checking ? null : _check,
                child: _checking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('检查更新'),
              ),
            ],
          ),
          if (!UpdateController.isUpdateSupported) ...[
            const SizedBox(height: 4),
            Text(
              UpdateController.unsupportedPlatformMessage,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('启动时自动检查更新',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text('从 GitHub Release 获取新版本（目前为手动确认安装）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    )),
            value: _autoCheck,
            onChanged: (v) async {
              setState(() => _autoCheck = v);
              await ref.read(updateControllerProvider.notifier).setAutoCheck(v);
            },
          ),
          const SizedBox(height: 4),
          Text(
            '非官方 B 站音乐播放器，与哔哩哔哩无关联。GPL-3.0 开源。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            'github.com/Sky2013cc/shiyin',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
