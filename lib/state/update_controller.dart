import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UpdateInfo {
  final String version;
  final String? notes;
  final String downloadUrl;
  final int size;

  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    this.notes,
    this.size = 0,
  });
}

enum UpdatePhase { idle, checking, downloading, ready, error }

class UpdateState {
  final UpdatePhase phase;
  final String currentVersion;
  final UpdateInfo? info;
  final double progress;
  final String? apkPath;
  final String? error;

  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.currentVersion = '',
    this.info,
    this.progress = 0,
    this.apkPath,
    this.error,
  });

  UpdateState copyWith({
    UpdatePhase? phase,
    String? currentVersion,
    UpdateInfo? info,
    double? progress,
    String? apkPath,
    String? error,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      currentVersion: currentVersion ?? this.currentVersion,
      info: info ?? this.info,
      progress: progress ?? this.progress,
      apkPath: apkPath ?? this.apkPath,
      error: error ?? this.error,
    );
  }
}

/// GitHub Release 自动更新：检查最新 tag、下载 arm64 APK、调用系统安装器。
class UpdateController extends StateNotifier<UpdateState> {
  UpdateController()
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (_) => true,
        )),
        super(const UpdateState());

  final Dio _dio;
  static const String _repo = 'Sky2013cc/shiyin';
  static const String _autoCheckKey = 'auto_update_check_v1';

  Future<String> currentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final v = '${info.version}+${info.buildNumber}';
      if (mounted) state = state.copyWith(currentVersion: info.version);
      return v;
    } catch (_) {
      return '0.0.0+0';
    }
  }

  Future<bool> autoCheckEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_autoCheckKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoCheck(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoCheckKey, value);
    } catch (_) {}
  }

  static int _parseVersion(String v) {
    final core = v.replaceFirst(RegExp(r'^v'), '').split('+').first.split('-').first;
    final parts = core.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
  }

  /// 检查 GitHub 上是否有新版本（只看正式 tag，忽略 draft / prerelease）。
  Future<UpdateInfo?> check() async {
    if (mounted) state = state.copyWith(phase: UpdatePhase.checking, error: null);
    try {
      final pkg = await PackageInfo.fromPlatform();
      final current = _parseVersion('${pkg.version}+${pkg.buildNumber}');
      final resp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$_repo/releases/latest',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );
      if (resp.statusCode != 200 || resp.data is! Map) {
        throw StateError('GitHub 返回 ${resp.statusCode}');
      }
      final data = Map<String, dynamic>.from(resp.data as Map);
      final tag = (data['tag_name'] as String? ?? '').trim();
      final latest = _parseVersion(tag);
      final assets = (data['assets'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (latest <= current) {
        if (mounted) {
          state = state.copyWith(
            phase: UpdatePhase.idle,
            currentVersion: pkg.version,
            error: null,
          );
        }
        return null;
      }
      Map<String, dynamic>? chosen;
      if (Platform.isWindows) {
        // Windows：发布的是完整目录压缩包
        chosen = assets.where((a) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          return name.contains('windows') && name.endsWith('.zip');
        }).firstOrNull;
        if (chosen == null) {
          throw StateError('该版本没有 Windows 版更新包');
        }
      } else {
        // Android：优先 arm64-v8a，其次 armeabi-v7a，最后任意 apk
        for (final key in ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
          for (final a in assets) {
            final name = (a['name'] as String? ?? '');
            if (name.endsWith('.apk') && name.contains(key)) {
              chosen = a;
              break;
            }
          }
          if (chosen != null) break;
        }
        chosen ??= assets
            .where((a) => (a['name'] as String? ?? '').endsWith('.apk'))
            .firstOrNull;
      }
      final url = chosen?['browser_download_url'] as String?;
      if (url == null || url.isEmpty) {
        throw StateError(Platform.isWindows ? '该版本没有 Windows 版更新包' : '该版本没有可下载的 APK');
      }
      final info = UpdateInfo(
        version: tag.replaceFirst(RegExp(r'^v'), ''),
        notes: data['body'] as String?,
        downloadUrl: url,
        size: (chosen?['size'] as num?)?.toInt() ?? 0,
      );
      if (mounted) {
        state = state.copyWith(
          phase: UpdatePhase.idle,
          currentVersion: pkg.version,
          info: info,
        );
      }
      return info;
    } catch (e) {
      if (mounted) state = state.copyWith(phase: UpdatePhase.error, error: e.toString());
      rethrow;
    }
  }

  Future<void> downloadAndInstall(UpdateInfo info) async {
    if (info.version.isEmpty) return;
    if (mounted) state = state.copyWith(phase: UpdatePhase.downloading, progress: 0, error: null);
    try {
      final File file;
      if (Platform.isWindows) {
        final dir = await getDownloadsDirectory() ?? await getTemporaryDirectory();
        file = File('${dir.path}\\shiyin-${info.version}-windows.zip');
      } else {
        final base = await getTemporaryDirectory();
        file = File('${base.path}/shiyin-${info.version}.apk');
      }
      var valid = await _isUsablePackage(file, info);
      if (!valid) {
        if (await file.exists()) {
          await file.delete();
        }
        final part = File('${file.path}.part');
        if (await part.exists()) await part.delete();
        final resp = await _dio.get<ResponseBody>(
          info.downloadUrl,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: true,
            validateStatus: (_) => true,
            receiveTimeout: const Duration(minutes: 10),
            headers: {'Accept': 'application/octet-stream'},
          ),
          onReceiveProgress: (received, total) {
            if (!mounted) return;
            final t = total > 0 ? total : info.size;
            if (t > 0) {
              state = state.copyWith(progress: (received / t).clamp(0.0, 1.0));
            }
          },
        );
        if ((resp.statusCode ?? 0) != 200 || resp.data == null) {
          throw StateError('下载失败 HTTP ${resp.statusCode}');
        }
        final sink = part.openWrite();
        var written = 0;
        await for (final chunk in resp.data!.stream) {
          sink.add(chunk);
          written += chunk.length;
        }
        await sink.flush();
        await sink.close();
        if (written < 1024 * 1024) {
          await part.delete();
          throw StateError('安装包下载不完整（只有 $written 字节）');
        }
        if (info.size > 0 && written != info.size) {
          await part.delete();
          throw StateError('安装包大小不符（$written / ${info.size}），已删除，请重试');
        }
        await part.rename(file.path);
        valid = await _isUsablePackage(file, info);
        if (!valid) {
          await file.delete();
          throw StateError('安装包校验失败（不是有效的 APK/ZIP），请重试');
        }
      }
      if (mounted) {
        state = state.copyWith(phase: UpdatePhase.ready, progress: 1, apkPath: file.path);
      }
      if (Platform.isWindows) {
        // 打开资源管理器并选中更新包，解压覆盖旧版即可
        try {
          await Process.run('explorer.exe', ['/select,', file.path]);
        } catch (_) {}
      } else {
        final result = await OpenFilex.open(
          file.path,
          type: 'application/vnd.android.package-archive',
        );
        if (result.type != ResultType.done) {
          throw StateError('无法调起安装器：${result.message}');
        }
      }
    } catch (e) {
      if (mounted) state = state.copyWith(phase: UpdatePhase.error, error: e.toString());
      rethrow;
    }
  }

  /// 校验下载好的安装包：大小匹配（如已知）、ZIP 魔数 PK\x03\x04。
  Future<bool> _isUsablePackage(File file, UpdateInfo info) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < 1024 * 1024) return false;
      if (info.size > 0 && len != info.size) return false;
      final raf = await file.open();
      final head = await raf.read(4);
      await raf.close();
      if (head.length < 4) return false;
      return head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04;
    } catch (_) {
      return false;
    }
  }
}

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) {
  return UpdateController();
});
