import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/lyrics/lyrics_provider.dart';
import '../../core/models/lyric.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';
import '../../core/util/song_purifier.dart';
import '../../source/bilibili/bili_source.dart';

enum DownloadStatus { queued, downloading, paused, done, failed }

class DownloadTask {
  final Track track;
  final DownloadStatus status;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String? filePath;
  final String? error;
  final String format;

  /// 下载时选择的音质（auto / hires / standard / id:<qualityId>）与展示标签。
  final String quality;
  final String qualityLabel;

  const DownloadTask({
    required this.track,
    required this.status,
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    this.filePath,
    this.error,
    this.format = '',
    this.quality = 'auto',
    this.qualityLabel = '',
  });

  DownloadTask copyWith({
    Track? track,
    DownloadStatus? status,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? filePath,
    String? error,
    bool clearError = false,
    String? format,
    String? quality,
    String? qualityLabel,
  }) {
    return DownloadTask(
      track: track ?? this.track,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      filePath: filePath ?? this.filePath,
      error: clearError ? null : (error ?? this.error),
      format: format ?? this.format,
      quality: quality ?? this.quality,
      qualityLabel: qualityLabel ?? this.qualityLabel,
    );
  }
}

class DownloadController extends StateNotifier<List<DownloadTask>> {
  DownloadController(this._source, {PurifierService? purifier, LyricsService? lyrics})
      : super(const []) {
    _purifier = purifier;
    _lyrics = lyrics;
  }

  final MusicSource _source;
  PurifierService? _purifier;
  LyricsService? _lyrics;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 30),
    validateStatus: (_) => true,
  ));

  Directory? _dir;
  bool _running = false;
  final Set<String> _paused = <String>{};
  final Set<String> _canceled = <String>{};

  void attachPurifier(PurifierService purifier) {
    _purifier = purifier;
  }

  Future<void> init() async {
    try {
      final base = await getApplicationSupportDirectory();
      _dir = Directory('${base.path}/downloads');
      if (!await _dir!.exists()) {
        await _dir!.create(recursive: true);
      }
      final indexFile = File('${_dir!.path}/index.json');
      if (!await indexFile.exists()) return;
      final raw = jsonDecode(await indexFile.readAsString());
      if (raw is! List) return;
      final tasks = <DownloadTask>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final path = item['filePath'] as String?;
        if (path == null || path.isEmpty) continue;
        if (!await File(path).exists()) continue;
        final trackJson = item['track'];
        if (trackJson is! Map) continue;
        final track = Track.fromJson(Map<String, dynamic>.from(trackJson))
            .copyWith(localPath: path);
        tasks.add(DownloadTask(
          track: track,
          status: DownloadStatus.done,
          progress: 1,
          receivedBytes: 0,
          totalBytes: 0,
          filePath: path,
          format: item['format'] as String? ?? '',
          quality: item['quality'] as String? ?? 'auto',
          qualityLabel: item['qualityLabel'] as String? ?? '',
        ));
      }
      if (mounted) state = tasks;
    } catch (_) {
      // ignore corrupt index
    }
  }

  /// 加入下载队列。仅下载音频轨（DASH audio），quality 可为 auto / hires / standard / id:<id>。
  Future<void> downloadTrack(
    Track track, {
    String quality = 'auto',
    bool purify = true,
  }) async {
    final existing = state.where((t) => t.track.id == track.id);
    if (existing.any((t) =>
        t.status == DownloadStatus.queued ||
        t.status == DownloadStatus.downloading ||
        t.status == DownloadStatus.done)) {
      return;
    }
    state = [
      ...state.where((t) => !(t.track.id == track.id && (t.status == DownloadStatus.failed || t.status == DownloadStatus.paused))),
      DownloadTask(
        track: track,
        status: DownloadStatus.queued,
        progress: 0,
        receivedBytes: 0,
        totalBytes: 0,
        quality: quality,
      ),
    ];
    _processQueue();
  }

  Future<void> togglePause(String trackId) async {
    final index = state.indexWhere((t) => t.track.id == trackId);
    if (index < 0) return;
    final task = state[index];
    if (task.status == DownloadStatus.downloading) {
      _paused.add(trackId);
      return;
    }
    if (task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed ||
        task.status == DownloadStatus.queued) {
      _paused.remove(trackId);
      _canceled.remove(trackId);
      _replace(trackId, task.copyWith(status: DownloadStatus.queued, clearError: true));
      _processQueue();
    }
  }

  Future<void> deleteTask(String trackId) async {
    final idx = state.indexWhere((t) => t.track.id == trackId);
    final task = idx >= 0 ? state[idx] : null;
    _paused.remove(trackId);
    _canceled.add(trackId);
    if (mounted) {
      state = [for (final t in state) if (t.track.id != trackId) t];
    }
    try {
      final dir = _dir;
      if (dir != null && task != null) {
        final path = task.filePath;
        if (path != null && await File(path).exists()) {
          await File(path).delete();
        } else {
          final safeName = trackId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
          for (final entity in dir.listSync()) {
            if (entity is File && entity.path.contains(safeName)) {
              await entity.delete();
            }
          }
        }
      }
      await _saveIndex();
    } catch (_) {}
  }

  Future<void> _processQueue() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final index = state.indexWhere((t) => t.status == DownloadStatus.queued);
        if (index < 0) break;
        await _runTask(index);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _runTask(int index) async {
    final task = state[index];
    final track = task.track;
    _canceled.remove(track.id);
    _paused.remove(track.id);
    _replace(track.id, task.copyWith(status: DownloadStatus.downloading, clearError: true));
    try {
      final stream = await _source.resolveStream(track, qualityPreference: task.quality);
      final dir = _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/downloads');
      if (!await dir.exists()) await dir.create(recursive: true);
      final safeName = track.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final ext = stream.extension;
      final finalFile = File('${dir.path}/$safeName$ext');
      final partFile = File('${dir.path}/$safeName$ext.part');
      final existingBytes = await partFile.exists() ? await partFile.length() : 0;
      final headers = <String, String>{
        ...stream.headers,
        'Accept-Encoding': 'identity',
        if (existingBytes > 0) 'Range': 'bytes=$existingBytes-',
      };
      final response = await _dio.get<ResponseBody>(
        stream.url,
        options: Options(
          headers: headers,
          responseType: ResponseType.stream,
          followRedirects: true,
        ),
      );
      final code = response.statusCode ?? 0;
      final body = response.data;
      if (body == null || (code != 200 && code != 206)) {
        throw BilibiliDownloadException('HTTP $code');
      }
      final startOffset = code == 206 ? existingBytes : 0;
      final contentLength =
          int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
      final total = contentLength > 0 ? startOffset + contentLength : 0;
      final sink = partFile.openWrite(
        mode: startOffset > 0 ? FileMode.append : FileMode.write,
      );
      var received = startOffset;
      var lastUpdate = DateTime.now();
      await for (final chunk in body.stream) {
        if (_canceled.contains(track.id)) {
          await sink.close();
          throw const _DownloadCanceled();
        }
        if (_paused.contains(track.id)) {
          await sink.flush();
          await sink.close();
          _replace(
            track.id,
            task.copyWith(
              status: DownloadStatus.paused,
              receivedBytes: received,
              totalBytes: total,
              progress: total > 0 ? (received / total).clamp(0.0, 1.0) : 0,
            ),
          );
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds > 250) {
          lastUpdate = now;
          _replace(
            track.id,
            task.copyWith(
              status: DownloadStatus.downloading,
              receivedBytes: received,
              totalBytes: total,
              progress: total > 0 ? (received / total).clamp(0.0, 1.0) : 0,
            ),
          );
        }
      }
      await sink.flush();
      await sink.close();
      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      // 净化：自动提取歌名/歌手并重命名（识别不到歌手则留空，不瞎填）
      var autoPurify = true;
      try {
        final prefs = await SharedPreferences.getInstance();
        autoPurify = prefs.getBool('auto_purify_download_v1') ?? true;
      } catch (_) {}
      var doneTrack = track.copyWith(localPath: finalFile.path);
      var doneFile = finalFile;
      var doneTitle = track.title;
      var doneArtist = track.artist;
      if (autoPurify) {
        try {
          final info = purifyByRules(track);
          if (info.isUsable) {
            final base = buildPurifiedBaseName(info, fallbackTitle: track.title);
            if (base.isNotEmpty) {
              final target = _uniqueFile(dir, base, ext, current: finalFile);
              if (target.path != finalFile.path) {
                await finalFile.rename(target.path);
                doneFile = target;
              }
            }
            doneTitle = info.title;
            doneArtist = info.artist;
            doneTrack = doneTrack.copyWith(
                title: doneTitle, artist: doneArtist, localPath: doneFile.path);
          }
        } catch (_) {}
      }
      // 顺带下载封面 + 歌词（离线可用）
      try {
        final meta = await _downloadExtras(
          track: doneTrack,
          audioFile: doneFile,
          safeName: safeName,
          dir: dir,
        );
        if (meta.isNotEmpty) {
          doneTrack = doneTrack.copyWith(extra: {...doneTrack.extra, ...meta});
        }
      } catch (_) {}
      _replace(
        track.id,
        DownloadTask(
          track: doneTrack,
          status: DownloadStatus.done,
          progress: 1,
          receivedBytes: received,
          totalBytes: received,
          filePath: doneFile.path,
          format: ext.replaceFirst('.', '').toUpperCase(),
          quality: task.quality,
          qualityLabel: stream.qualityLabel,
        ),
      );
      await _saveIndex();
    } on _DownloadCanceled {
      return;
    } catch (error) {
      if (_canceled.contains(track.id)) return;
      _replace(
        track.id,
        task.copyWith(status: DownloadStatus.failed, error: error.toString()),
      );
    }
  }

  /// 下载封面（jpg）和歌词（lrc）。放在 downloads/meta/<id>.jpg|lrc，
  /// 同时复制到音频文件同名的 .jpg/.lrc，方便导出后其他播放器识别。
  Future<Map<String, String>> _downloadExtras({
    required Track track,
    required File audioFile,
    required String safeName,
    required Directory dir,
  }) async {
    final out = <String, String>{};
    final metaDir = Directory('${dir.path}/meta');
    if (!await metaDir.exists()) await metaDir.create(recursive: true);
    final baseNoExt = audioFile.path.contains('.')
        ? audioFile.path.substring(0, audioFile.path.lastIndexOf('.'))
        : audioFile.path;

    // 1) 封面
    final coverUrl = track.coverUrl;
    if (coverUrl != null && coverUrl.startsWith('http')) {
      try {
        final resp = await _dio.get<List<int>>(
          coverUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              'Referer': 'https://www.bilibili.com/',
              'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Shiyin/0.9',
            },
          ),
        );
        final bytes = resp.data;
        if ((resp.statusCode ?? 0) == 200 && bytes != null && bytes.length > 1024) {
          final metaCover = File('${metaDir.path}/$safeName.jpg');
          await metaCover.writeAsBytes(bytes, flush: true);
          final sibling = File('$baseNoExt.jpg');
          if (sibling.path != metaCover.path) {
            await sibling.writeAsBytes(bytes, flush: true);
          }
          out['localCover'] = metaCover.path;
        }
      } catch (_) {}
    }

    // 2) 歌词
    try {
      Lyric? lyric;
      if (_lyrics != null) {
        lyric = await _lyrics!.fetchLyrics(track);
      } else if (_source is BiliSource) {
        lyric = await _source.fetchSubtitleLyric(track);
      }
      if (lyric != null && !lyric.isEmpty) {
        final text = _lyricToLrc(lyric);
        if (text.trim().isNotEmpty) {
          final metaLrc = File('${metaDir.path}/$safeName.lrc');
          await metaLrc.writeAsString(text, flush: true);
          final sibling = File('$baseNoExt.lrc');
          if (sibling.path != metaLrc.path) {
            await sibling.writeAsString(text, flush: true);
          }
          out['localLyric'] = metaLrc.path;
        }
      }
    } catch (_) {}

    return out;
  }

  static String _lyricToLrc(Lyric lyric) {
    if (lyric.synced && lyric.lines.isNotEmpty) {
      final buf = StringBuffer();
      for (final line in lyric.lines) {
        final ms = line.time.inMilliseconds;
        final m = (ms ~/ 60000).toString().padLeft(2, '0');
        final s = ((ms % 60000) ~/ 1000).toString().padLeft(2, '0');
        final cs = ((ms % 1000) ~/ 10).toString().padLeft(2, '0');
        buf.writeln('[$m:$s.$cs]${line.text}');
      }
      return buf.toString();
    }
    final raw = lyric.raw ?? '';
    if (raw.trim().isNotEmpty) return raw;
    return lyric.lines.map((l) => l.text).join('\n');
  }

  File _uniqueFile(Directory dir, String base, String ext, {File? current}) {
    var name = base;
    var file = File('${dir.path}/$name$ext');
    var n = 2;
    while (file.existsSync() && (current == null || file.path != current.path)) {
      name = '$base ($n)';
      file = File('${dir.path}/$name$ext');
      n++;
    }
    return file;
  }

  /// 规则净化（重新按标题提取并重命名）。
  Future<void> purifyWithRules(String trackId) async {
    final index = state.indexWhere((t) => t.track.id == trackId);
    if (index < 0) return;
    final task = state[index];
    if (task.status != DownloadStatus.done || task.filePath == null) return;
    final info = purifyByRules(task.track);
    if (!info.isUsable) return;
    await _applyName(task, info.title, info.artist);
  }

  /// AI 净化：严格提示 + 校验（歌手必须出现在原始标题/UP 主中，否则置空）。
  Future<void> purifyWithAi(String trackId) async {
    final index = state.indexWhere((t) => t.track.id == trackId);
    if (index < 0) return;
    final task = state[index];
    if (task.status != DownloadStatus.done || task.filePath == null) return;
    final purifier = _purifier;
    if (purifier == null) {
      throw StateError('AI 服务尚未初始化');
    }
    final info = await purifier.purifyByAi(task.track);
    await _applyName(task, info.title, info.artist);
  }

  Future<void> _applyName(DownloadTask task, String title, String artist) async {
    final oldPath = task.filePath;
    if (oldPath == null) return;
    final oldFile = File(oldPath);
    final extIdx = oldPath.lastIndexOf('.');
    final ext = extIdx > 0 ? oldPath.substring(extIdx) : '';
    final dir = oldFile.parent;
    final base = buildPurifiedBaseName(SongInfo(title, artist), fallbackTitle: title);
    final target = _uniqueFile(dir, base, ext, current: oldFile);
    var finalPath = oldPath;
    if (target.path != oldPath) {
      if (await oldFile.exists()) {
        await oldFile.rename(target.path);
        finalPath = target.path;
      }
    }
    final updatedTrack = task.track.copyWith(
      title: title.trim().isEmpty ? task.track.title : title.trim(),
      artist: artist.trim(),
      localPath: finalPath,
    );
    _replace(
      task.track.id,
      task.copyWith(track: updatedTrack, filePath: finalPath),
    );
    await _saveIndex();
  }

  /// 用户手动重命名：输入新的文件名（不含扩展名，如「歌名 - 歌手」）。
  Future<void> renameTask(String trackId, String newBaseName) async {
    final index = state.indexWhere((t) => t.track.id == trackId);
    if (index < 0) return;
    final task = state[index];
    if (task.status != DownloadStatus.done || task.filePath == null) return;
    final raw = newBaseName.trim();
    if (raw.isEmpty) return;
    var title = raw;
    var artist = task.track.artist;
    final sepIdx = raw.indexOf(' - ');
    if (sepIdx > 0) {
      title = raw.substring(0, sepIdx).trim();
      artist = raw.substring(sepIdx + 3).trim();
    } else {
      artist = '';
    }
    await _applyName(task, title, artist);
  }

  DownloadTask? taskFor(String trackId) {
    final matches = state.where((t) => t.track.id == trackId);
    return matches.isEmpty ? null : matches.first;
  }

  void _replace(String trackId, DownloadTask next) {
    if (!mounted) return;
    state = [
      for (final task in state) task.track.id == trackId ? next : task,
    ];
  }

  Future<void> _saveIndex() async {
    final dir = _dir;
    if (dir == null) return;
    final done = state.where((t) => t.status == DownloadStatus.done && t.filePath != null);
    final payload = done
        .map((t) => {
              'track': t.track.toJson(),
              'filePath': t.filePath,
              'format': t.format,
              'quality': t.quality,
              'qualityLabel': t.qualityLabel,
            })
        .toList();
    final tmp = File('${dir.path}/index.json.tmp');
    await tmp.writeAsString(jsonEncode(payload));
    await tmp.rename('${dir.path}/index.json');
  }
}

class _DownloadCanceled implements Exception {
  const _DownloadCanceled();
}

class BilibiliDownloadException implements Exception {
  final String message;
  const BilibiliDownloadException(this.message);
  @override
  String toString() => message;
}
