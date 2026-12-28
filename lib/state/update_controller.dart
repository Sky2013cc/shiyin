import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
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

  /// GitHub Release asset 提供的 SHA-256（小写十六进制），无则为 null。
  /// 来源只能是 asset 的 `digest`（`sha256:<hex>`）字段，不做任何推测。
  final String? sha256;

  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    this.notes,
    this.size = 0,
    this.sha256,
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

  /// 哨兵值：区分「不传该字段」与「显式传 null 清空」。
  static const Object _unset = Object();

  UpdateState copyWith({
    UpdatePhase? phase,
    String? currentVersion,
    Object? info = _unset,
    double? progress,
    Object? apkPath = _unset,
    Object? error = _unset,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      currentVersion: currentVersion ?? this.currentVersion,
      info: identical(info, _unset) ? this.info : info as UpdateInfo?,
      progress: progress ?? this.progress,
      apkPath: identical(apkPath, _unset) ? this.apkPath : apkPath as String?,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// 比较两个版本号，返回负数 / 0 / 正数（a < b / a == b / a > b）。
///
/// 与 semver 的一处刻意不同：核心版本与预发布标识都相同时，继续比较
/// `+build` 号（缺省按 0）。这样只 bump build 的修复版
/// （如 `0.9.1+11` -> `0.9.1+12`）也能被检测到；代价是发版 tag 必须
/// 带上 build 号（`v0.9.1+12`），CI 会校验 tag 与 pubspec 一致。
/// 预发布版小于同核心的正式版（`1.0.0-beta < 1.0.0`）。
int compareUpdateVersions(String a, String b) {
  final pa = _VersionParts.parse(a);
  final pb = _VersionParts.parse(b);
  final len = pa.core.length > pb.core.length ? pa.core.length : pb.core.length;
  for (var i = 0; i < len; i++) {
    final x = i < pa.core.length ? pa.core[i] : 0;
    final y = i < pb.core.length ? pb.core[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  final pre = _comparePrerelease(pa.prerelease, pb.prerelease);
  if (pre != 0) return pre;
  return pa.build.compareTo(pb.build);
}

class _VersionParts {
  final List<int> core;
  final List<String> prerelease;
  final int build;

  const _VersionParts(this.core, this.prerelease, this.build);

  factory _VersionParts.parse(String v) {
    var s = v.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    var build = 0;
    final plus = s.indexOf('+');
    if (plus >= 0) {
      // build 可能是 "12" 或 "12.1"，取首段的数字部分。
      final raw = s.substring(plus + 1).split('.').first;
      build = int.tryParse(RegExp(r'^\d+').firstMatch(raw)?.group(0) ?? '') ?? 0;
      s = s.substring(0, plus);
    }
    var prerelease = const <String>[];
    final dash = s.indexOf('-');
    if (dash >= 0) {
      prerelease = s.substring(dash + 1).split('.');
      s = s.substring(0, dash);
    }
    final core = s
        .split('.')
        .map((e) => int.tryParse(RegExp(r'^\d+').firstMatch(e)?.group(0) ?? '') ?? 0)
        .toList();
    return _VersionParts(core, prerelease, build);
  }
}

int _comparePrerelease(List<String> a, List<String> b) {
  if (a.isEmpty && b.isEmpty) return 0;
  if (a.isEmpty) return 1; // 正式版 > 预发布版
  if (b.isEmpty) return -1;
  final len = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < len; i++) {
    if (i >= a.length) return -1;
    if (i >= b.length) return 1;
    final x = int.tryParse(a[i]);
    final y = int.tryParse(b[i]);
    final c = (x != null && y != null) ? x.compareTo(y) : a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return 0;
}

/// 从 GitHub Release asset 中解析 SHA-256，解析不到返回 null。
///
/// GitHub API 的 asset 带 `digest: "sha256:<hex>"` 字段（较新的 release
/// 才有）；个别来源也可能直接给 `sha256` 字段。只接受 64 位十六进制，
/// 其余一律当作没有，避免拿错误格式去校验导致误杀。
String? parseAssetSha256(Map<String, dynamic> asset) {
  final hex = RegExp(r'^[0-9a-fA-F]{64}$');
  final digest = asset['digest'];
  if (digest is String && digest.toLowerCase().startsWith('sha256:')) {
    final value = digest.substring('sha256:'.length).trim();
    if (hex.hasMatch(value)) return value.toLowerCase();
  }
  final raw = asset['sha256'];
  if (raw is String && hex.hasMatch(raw.trim())) return raw.trim().toLowerCase();
  return null;
}

/// 已知的 Android ABI 文件名标记（Flutter `--split-per-abi` 产物命名）。
const List<String> kAndroidAbiTokens = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

/// 本机进程 ABI 对应的 Android ABI 名，无法判断时返回 null。
///
/// 用的是进程 ABI 而非设备支持列表：32 位进程跑在 64 位设备上时选
/// armeabi-v7a，虽然不是最优，但一定能装、能跑。
String? currentAndroidAbi() {
  switch (Abi.current()) {
    case Abi.androidArm64:
      return 'arm64-v8a';
    case Abi.androidArm:
      return 'armeabi-v7a';
    case Abi.androidX64:
      return 'x86_64';
    case Abi.androidIA32:
      return 'x86';
    default:
      return null;
  }
}

/// 在 asset 文件名中挑与本机 ABI 匹配的 APK，挑不到返回 null。
///
/// 规则：优先文件名带本机 ABI 标记的；其次通用包（文件名不带任何已知
/// ABI 标记）；绝不退而求其次选其他架构的包（装不上还误导用户）。
/// [abi] 为 null（判断不出本机架构）时只接受通用包。
String? selectAndroidApkAssetName(List<String> names, String? abi) {
  final apks = names.where((n) => n.toLowerCase().endsWith('.apk')).toList();
  if (abi != null) {
    for (final name in apks) {
      final lower = name.toLowerCase();
      // 注意 x86 是 x86_64 的子串，32 位设备不能误选 64 位包。
      if (lower.contains(abi) && !(abi == 'x86' && lower.contains('x86_64'))) {
        return name;
      }
    }
  }
  for (final name in apks) {
    final lower = name.toLowerCase();
    if (!kAndroidAbiTokens.any(lower.contains)) return name;
  }
  return null;
}

/// GitHub Release 自动更新：检查最新 tag、下载与本机架构匹配的 APK /
/// Windows 压缩包、校验完整性后调用系统安装器 / 资源管理器。
class UpdateController extends StateNotifier<UpdateState> {
  UpdateController()
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (_) => true,
        )),
        super(const UpdateState());

  final Dio _dio;
  bool _downloading = false;
  CancelToken? _downloadCancelToken;
  Future<UpdateInfo?>? _checkFuture;

  /// 应用内更新只支持 Android（APK）与 Windows（压缩包）；
  /// 其他平台明确提示去 GitHub 手动下载，不走错分支。
  static bool get isUpdateSupported =>
      Platform.isAndroid || Platform.isWindows;

  static const String unsupportedPlatformMessage =
      '当前平台暂不支持应用内更新，请到 GitHub Release 手动下载最新版';

  /// 取消进行中的更新包下载；无下载时无操作。取消后状态回到
  /// idle、半成品文件被清理，可直接重试。
  void cancelDownload() {
    _downloadCancelToken?.cancel('用户取消更新下载');
  }

  @override
  void dispose() {
    cancelDownload();
    _dio.close(force: true);
    super.dispose();
  }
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

  /// 更新包下载地址是否可信：只接受 https 的 GitHub 域名。
  /// browser_download_url 来自远端 JSON，不校验的话被篡改的响应
  /// 可以把下载指向任意服务器。
  static bool isTrustedUpdateUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'github.com' ||
        host == 'objects.githubusercontent.com' ||
        host.endsWith('.githubusercontent.com');
  }

  /// 检查 GitHub 上是否有新版本（只看正式 tag，忽略 draft / prerelease）。
  /// 并发调用共享同一次检查；下载进行中不启动检查，避免检查的
  /// 状态写入覆盖下载进度/阶段。
  Future<UpdateInfo?> check() {
    if (_downloading) return Future<UpdateInfo?>.value(state.info);
    final inFlight = _checkFuture;
    if (inFlight != null) return inFlight;
    late Future<UpdateInfo?> future;
    future = _check().whenComplete(() {
      if (identical(_checkFuture, future)) _checkFuture = null;
    });
    _checkFuture = future;
    return future;
  }

  Future<UpdateInfo?> _check() async {
    if (mounted) state = state.copyWith(phase: UpdatePhase.checking, error: null);
    try {
      final pkg = await PackageInfo.fromPlatform();
      final current = '${pkg.version}+${pkg.buildNumber}';
      if (!isUpdateSupported) {
        if (mounted && !_downloading) {
          state = state.copyWith(currentVersion: pkg.version);
        }
        throw StateError(unsupportedPlatformMessage);
      }
      final resp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$_repo/releases/latest',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );
      if (resp.statusCode != 200 || resp.data is! Map) {
        throw StateError('GitHub 返回 ${resp.statusCode}');
      }
      final data = Map<String, dynamic>.from(resp.data as Map);
      final tag = (data['tag_name'] as String? ?? '').trim();
      final assets = (data['assets'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (compareUpdateVersions(tag, current) <= 0) {
        // 检查期间开始了下载时不要覆盖下载状态（见 check 的守卫）。
        if (mounted && !_downloading) {
          state = state.copyWith(
            phase: UpdatePhase.idle,
            currentVersion: pkg.version,
            info: null,
            apkPath: null,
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
      } else if (Platform.isAndroid) {
        final abi = currentAndroidAbi();
        final name = selectAndroidApkAssetName(
          assets.map((a) => a['name'] as String? ?? '').toList(),
          abi,
        );
        if (name == null) {
          throw StateError(abi == null
              ? '无法判断本机架构，且该版本没有通用 APK，请到 GitHub 手动下载'
              : '该版本没有适用于本机架构（$abi）的 APK，请到 GitHub 手动下载');
        }
        chosen = assets.firstWhere((a) => (a['name'] as String? ?? '') == name);
      } else {
        // 已在检查开头拦截，这里只是防御性兜底，不把其他平台当 Android。
        throw StateError(unsupportedPlatformMessage);
      }
      final url = chosen['browser_download_url'] as String?;
      if (url == null || url.isEmpty) {
        throw StateError(Platform.isWindows ? '该版本没有 Windows 版更新包' : '该版本没有可下载的 APK');
      }
      if (!isTrustedUpdateUrl(url)) {
        throw StateError('更新包下载地址不是 GitHub 域名，已拒绝');
      }
      final info = UpdateInfo(
        version: tag.replaceFirst(RegExp(r'^v'), ''),
        notes: data['body'] as String?,
        downloadUrl: url,
        size: (chosen['size'] as num?)?.toInt() ?? 0,
        sha256: parseAssetSha256(chosen),
      );
      if (mounted && !_downloading) {
        state = state.copyWith(
          phase: UpdatePhase.idle,
          currentVersion: pkg.version,
          info: info,
          error: null,
        );
      }
      return info;
    } catch (e) {
      if (mounted && !_downloading) {
        state = state.copyWith(phase: UpdatePhase.error, error: e.toString());
      }
      rethrow;
    }
  }

  Future<void> downloadAndInstall(UpdateInfo info) async {
    if (info.version.isEmpty || _downloading) return;
    if (!isUpdateSupported) {
      if (mounted) {
        state = state.copyWith(
          phase: UpdatePhase.error,
          error: unsupportedPlatformMessage,
        );
      }
      throw StateError(unsupportedPlatformMessage);
    }
    _downloading = true;
    final cancelToken = CancelToken();
    _downloadCancelToken = cancelToken;
    try {
      await _downloadAndInstall(info, cancelToken);
    } finally {
      _downloading = false;
      if (identical(_downloadCancelToken, cancelToken)) {
        _downloadCancelToken = null;
      }
    }
  }

  Future<void> _downloadAndInstall(
    UpdateInfo info,
    CancelToken cancelToken,
  ) async {
    if (mounted) {
      state = state.copyWith(
        phase: UpdatePhase.downloading,
        progress: 0,
        apkPath: null,
        error: null,
      );
    }
    File? partFile;
    try {
      // 纵深防御：info 可能不是经 check() 构造的，下载前再验一次地址。
      if (!isTrustedUpdateUrl(info.downloadUrl)) {
        throw StateError('更新包下载地址不是 GitHub 域名，已拒绝');
      }
      // 版本号来自远端 tag，进文件名之前先清洗，防路径穿越。
      final safeVersion = info.version.replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
      final File file;
      if (Platform.isWindows) {
        // 落应用私有目录（%APPDATA% 下本应用的 support 目录），而不是
        // 公共下载目录：后者任何程序都能预置同名文件等着被复用/打开。
        final support = await getApplicationSupportDirectory();
        final dir = Directory('${support.path}${Platform.pathSeparator}updates');
        await dir.create(recursive: true);
        file = File('${dir.path}${Platform.pathSeparator}shiyin-$safeVersion-windows.zip');
      } else {
        // Android 的临时目录本身就是应用私有目录。
        final base = await getTemporaryDirectory();
        file = File('${base.path}/shiyin-$safeVersion.apk');
      }
      // 只有带 SHA-256 且校验通过的已有文件才复用；没有哈希时无法区分
      // 上次下载的包和被预置的同名文件，一律重新下载（限制见 _isUsablePackage）。
      var valid = info.sha256 != null && await _isUsablePackage(file, info);
      if (!valid) {
        if (await file.exists()) {
          await file.delete();
        }
        final part = File('${file.path}.part');
        partFile = part;
        if (await part.exists()) await part.delete();
        final resp = await _dio.get<ResponseBody>(
          info.downloadUrl,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: true,
            validateStatus: (_) => true,
            receiveTimeout: const Duration(minutes: 10),
            headers: {'Accept': 'application/octet-stream'},
          ),
          onReceiveProgress: (received, total) {
            if (!mounted || cancelToken.isCancelled) return;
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
        var oversize = false;
        try {
          await for (final chunk in resp.data!.stream) {
            written += chunk.length;
            // 已知预期大小时超量立即中止，不等写满磁盘再比对。
            if (info.size > 0 && written > info.size) {
              oversize = true;
              break;
            }
            sink.add(chunk);
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (cancelToken.isCancelled) {
          if (await part.exists()) await part.delete();
          throw DioException(
            requestOptions: resp.requestOptions,
            type: DioExceptionType.cancel,
            error: '用户取消更新下载',
          );
        }
        if (oversize) {
          if (await part.exists()) await part.delete();
          throw StateError('安装包大小超出预期（>${info.size} 字节），已删除，请重试');
        }
        if (written < 1024 * 1024) {
          await part.delete();
          throw StateError('安装包下载不完整（只有 $written 字节）');
        }
        if (info.size > 0 && written != info.size) {
          await part.delete();
          throw StateError('安装包大小不符（$written / ${info.size}），已删除，请重试');
        }
        final contentLength =
            int.tryParse(resp.headers.value(Headers.contentLengthHeader) ?? '');
        if (contentLength != null && contentLength > 0 && written != contentLength) {
          await part.delete();
          throw StateError('安装包下载不完整（$written / $contentLength），已删除，请重试');
        }
        await part.rename(file.path);
        valid = await _isUsablePackage(file, info);
        if (!valid) {
          await file.delete();
          throw StateError(info.sha256 != null
              ? '安装包 SHA-256 校验失败，已删除，请重试'
              : '安装包校验失败（大小或格式不符），请重试');
        }
      }
      if (cancelToken.isCancelled) {
        // 校验/复用阶段按了取消：不调起安装器。完整包保留，
        // 重试时经 SHA-256 校验可直接复用。
        throw DioException(
          requestOptions: RequestOptions(path: info.downloadUrl),
          type: DioExceptionType.cancel,
          error: '用户取消更新下载',
        );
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
      final cancelled = cancelToken.isCancelled ||
          (e is DioException && e.type == DioExceptionType.cancel);
      if (cancelled) {
        // 用户主动取消不是失败：清半成品，状态回 idle 可直接重试，
        // 不向上抛，避免 UI 弹「更新失败」。
        try {
          final part = partFile;
          if (part != null && await part.exists()) await part.delete();
        } catch (_) {}
        if (mounted) {
          state = state.copyWith(
            phase: UpdatePhase.idle,
            progress: 0,
            apkPath: null,
            error: null,
          );
        }
        return;
      }
      if (mounted) state = state.copyWith(phase: UpdatePhase.error, error: e.toString());
      rethrow;
    }
  }

  /// 校验安装包：大小匹配（如已知）、ZIP 魔数 PK\x03\x04，
  /// 以及 SHA-256（如 asset 提供了 digest）。
  ///
  /// 限制：旧 release 的 asset 可能没有 `digest` 字段，此时只能靠
  /// asset 大小 + Content-Length + 魔数判断下载是否完整，无法验证
  /// 内容未被篡改；完整性最终依赖 HTTPS 与 GitHub 本身。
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
      if (!(head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04)) {
        return false;
      }
      final expected = info.sha256;
      if (expected != null) {
        final digest = await sha256.bind(file.openRead()).first;
        if (digest.toString().toLowerCase() != expected.toLowerCase()) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) {
  return UpdateController();
});
