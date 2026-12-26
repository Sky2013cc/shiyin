import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';

/// 存储空间管理：展示下载、封面歌词、缓存占用，支持清理。
class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  bool _loading = true;
  int _downloadBytes = 0;
  int _downloadCount = 0;
  int _metaBytes = 0;
  int _metaCount = 0;
  int _cacheBytes = 0;
  int _prefsBytes = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    var dl = 0, dlCount = 0, meta = 0, metaCount = 0, cache = 0, prefs = 0;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/downloads');
      if (await dir.exists()) {
        await for (final e in dir.list(recursive: false)) {
          if (e is File) {
            final name = e.path.split(Platform.pathSeparator).last;
            if (name == 'index.json') continue;
            dl += await e.length();
            dlCount++;
          } else if (e is Directory && nameOfDir(e) == 'meta') {
            await for (final f in e.list()) {
              if (f is File) {
                meta += await f.length();
                metaCount++;
              }
            }
          }
        }
      }
    } catch (_) {}
    try {
      final tmp = await getTemporaryDirectory();
      if (await tmp.exists()) {
        await for (final e in tmp.list(recursive: true)) {
          if (e is File) {
            try {
              cache += await e.length();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    try {
      final sp = await SharedPreferences.getInstance();
      for (final k in sp.getKeys()) {
        final v = sp.get(k);
        if (v is String) prefs += v.length;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _downloadBytes = dl;
      _downloadCount = dlCount;
      _metaBytes = meta;
      _metaCount = metaCount;
      _cacheBytes = cache;
      _prefsBytes = prefs;
      _loading = false;
    });
  }

  static String nameOfDir(Directory d) =>
      d.path.split(Platform.pathSeparator).last;

  static String _fmt(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  Future<void> _clearCache() async {
    try {
      final tmp = await getTemporaryDirectory();
      if (await tmp.exists()) {
        await for (final e in tmp.list()) {
          try {
            await e.delete(recursive: true);
          } catch (_) {}
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('缓存已清理')),
        );
      }
    } catch (_) {}
    await _refresh();
  }

  Future<void> _clearMeta() async {
    try {
      final base = await getApplicationSupportDirectory();
      final meta = Directory('${base.path}/downloads/meta');
      if (await meta.exists()) await meta.delete(recursive: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('封面与歌词缓存已清理')),
        );
      }
    } catch (_) {}
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _downloadBytes + _metaBytes + _cacheBytes + _prefsBytes;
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
                          child: Text('存储空间', style: Theme.of(context).textTheme.titleLarge),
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
                      Glass(
                        borderRadius: 26,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('拾音共占用', style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: 4),
                            Text(
                              _loading ? '计算中…' : _fmt(total),
                              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _row(
                        context,
                        icon: Icons.download_done_rounded,
                        title: '离线下载',
                        subtitle: _loading ? '' : '$_downloadCount 个文件 · ${_fmt(_downloadBytes)}',
                      ),
                      const SizedBox(height: 10),
                      _row(
                        context,
                        icon: Icons.image_rounded,
                        title: '封面与歌词',
                        subtitle: _loading ? '' : '$_metaCount 个文件 · ${_fmt(_metaBytes)}',
                        action: TextButton(
                          onPressed: _metaCount == 0 ? null : _clearMeta,
                          child: const Text('清理'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _row(
                        context,
                        icon: Icons.cleaning_services_rounded,
                        title: '临时缓存',
                        subtitle: _loading ? '' : _fmt(_cacheBytes),
                        action: TextButton(
                          onPressed: _clearCache,
                          child: const Text('清理'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _row(
                        context,
                        icon: Icons.tune_rounded,
                        title: '设置与歌单数据',
                        subtitle: _loading ? '' : _fmt(_prefsBytes),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: TextButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重新统计'),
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

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? action,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      borderRadius: 22,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: scheme.primaryContainer,
            ),
            child: Icon(icon, color: scheme.onPrimaryContainer, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty)
                  Text(subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          )),
              ],
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }
}
