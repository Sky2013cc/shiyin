import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/models/track.dart';
import '../../core/source/source_api.dart';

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

  const DownloadTask({
    required this.track,
    required this.status,
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    this.filePath,
    this.error,
    this.format = '',
  });

  DownloadTask copyWith({
    DownloadStatus? status,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? filePath,
    String? error,
    bool clearError = false,
    String? format,
  }) {
    return DownloadTask(
      track: track,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      filePath: filePath ?? this.filePath,
      error: clearError ? null : (error ?? this.error),
      format: format ?? this.format,
    );
  }
}

class DownloadController extends StateNotifier<List<DownloadTask>> {
  DownloadController(this._source) : super(const []);

  final MusicSource _source;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 30),
    validateStatus: (_) => true,
  ));

  Directory? _dir;
  bool _running = false;
  final Set<String> _paused = <String>{};
  final Set<String> _canceled = <String>{};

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
        ));
      }
      if (mounted) state = tasks;
    } catch (_) {
      // ignore corrupt index
    }
  }

  Future<void> downloadTrack(Track track) async {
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
        final safeName = trackId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        for (final entity in dir.listSync()) {
          if (entity is File && entity.path.contains(safeName)) {
            await entity.delete();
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
      final stream = await _source.resolveStream(track);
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
      _replace(
        track.id,
        DownloadTask(
          track: track.copyWith(localPath: finalFile.path),
          status: DownloadStatus.done,
          progress: 1,
          receivedBytes: received,
          totalBytes: received,
          filePath: finalFile.path,
          format: ext.replaceFirst('.', '').toUpperCase(),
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
