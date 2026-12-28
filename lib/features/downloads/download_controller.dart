import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/lyrics/lyrics_provider.dart';
import '../../core/models/lyric.dart';
import '../../core/models/stream_info.dart';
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

  /// 下载时选择的音质（auto / hires / standard / `id:<qualityId>`）与展示标签。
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

  /// 已删除的 trackId：防止 init 恢复时把刚删掉的任务从旧索引里复活。
  /// 重新加入下载时清除。
  final Set<String> _removedIds = <String>{};
  Future<void>? _initFuture;
  Future<void> _saveChain = Future<void>.value();

  void attachPurifier(PurifierService purifier) {
    _purifier = purifier;
  }

  @override
  void dispose() {
    _dio.close();
    super.dispose();
  }

  /// 恢复已完成下载。并发调用共享同一次恢复；恢复是合并而不是覆盖：
  /// init 期间新加入/正在下载/已完成的任务不会被恢复结果冲掉，
  /// 期间被删除的任务也不会从旧索引里复活。
  Future<void> init() {
    final inFlight = _initFuture;
    if (inFlight != null) return inFlight;
    late Future<void> future;
    future = _init().whenComplete(() {
      if (identical(_initFuture, future)) _initFuture = null;
    });
    _initFuture = future;
    return future;
  }

  /// init 正在进行时等它完成。恢复完成前落盘会用不含已恢复任务的
  /// state 覆盖索引，把已下载任务从索引里抹掉；恢复完成前查任务
  /// 也会漏掉只存在于索引里的任务。
  Future<void> _awaitInitIfRunning() async {
    final inFlight = _initFuture;
    if (inFlight == null) return;
    try {
      await inFlight;
    } catch (_) {}
  }

  Future<void> _init() async {
    try {
      final base = await getApplicationSupportDirectory();
      _dir = Directory('${base.path}/downloads');
      if (!await _dir!.exists()) {
        await _dir!.create(recursive: true);
      }
      var indexFile = File('${_dir!.path}/index.json');
      if (!await indexFile.exists()) {
        // 保存索引时是先写 tmp 再删旧索引 rename 过去的：若恰好在
        // 两步之间崩溃，index.json 不存在但 tmp 是完整的新索引，兜底读它。
        final tmpFile = File('${_dir!.path}/index.json.tmp');
        if (!await tmpFile.exists()) return;
        indexFile = tmpFile;
      }
      final raw = jsonDecode(await indexFile.readAsString());
      if (raw is! List) return;
      final restored = <DownloadTask>[];
      final seenIds = <String>{};
      final seenPaths = <String>{};
      for (final item in raw) {
        // 逐条容错：一条坏数据只跳过它自己，不拖垮整份索引。
        try {
          if (item is! Map) continue;
          final trackJson = item['track'];
          if (trackJson is! Map) continue;
          var track = Track.fromJson(Map<String, dynamic>.from(trackJson));
          if (track.id.isEmpty) continue;
          // 旧索引没有 status 字段，默认是已完成；新索引里未完成任务
          // （queued/downloading/paused/failed）一律恢复为 paused，
          // 由用户手动继续，不会在启动时自动开跑。
          final statusName = item['status'];
          final isDone = statusName == null || statusName == 'done';
          final path = item['filePath'];
          final filePath = path is String && path.isNotEmpty ? path : null;
          if (seenIds.contains(track.id)) continue;
          if (filePath != null && seenPaths.contains(filePath)) continue;
          final format = item['format'] is String ? item['format'] as String : '';
          final quality =
              item['quality'] is String ? item['quality'] as String : 'auto';
          final qualityLabel =
              item['qualityLabel'] is String ? item['qualityLabel'] as String : '';
          if (isDone) {
            if (filePath == null) continue;
            final file = File(filePath);
            if (!await file.exists()) continue;
            final size = await file.length();
            if (size <= 0) continue;
            track = track.copyWith(localPath: filePath);
            seenIds.add(track.id);
            seenPaths.add(filePath);
            restored.add(DownloadTask(
              track: track,
              status: DownloadStatus.done,
              progress: 1,
              receivedBytes: size,
              totalBytes: size,
              filePath: filePath,
              format: format,
              quality: quality,
              qualityLabel: qualityLabel,
            ));
          } else {
            final received = item['receivedBytes'] is num
                ? (item['receivedBytes'] as num).toInt()
                : 0;
            final total = item['totalBytes'] is num
                ? (item['totalBytes'] as num).toInt()
                : 0;
            if (filePath != null) {
              track = track.copyWith(localPath: filePath);
            }
            seenIds.add(track.id);
            if (filePath != null) seenPaths.add(filePath);
            restored.add(DownloadTask(
              track: track,
              status: DownloadStatus.paused,
              progress: total > 0
                  ? (received / total).clamp(0.0, 1.0)
                  : (item['progress'] is num
                      ? (item['progress'] as num).toDouble().clamp(0.0, 1.0)
                      : 0),
              receivedBytes: received,
              totalBytes: total,
              filePath: filePath,
              error: item['error'] is String ? item['error'] as String : null,
              format: format,
              quality: quality,
              qualityLabel: qualityLabel,
            ));
          }
        } catch (_) {
          continue;
        }
      }
      if (!mounted) return;
      final current = state;
      final currentIds = current.map((t) => t.track.id).toSet();
      final currentPaths =
          current.map((t) => t.filePath).whereType<String>().toSet();
      final merged = <DownloadTask>[
        for (final task in restored)
          if (!currentIds.contains(task.track.id) &&
              !_removedIds.contains(task.track.id) &&
              !currentPaths.contains(task.filePath))
            task,
        ...current,
      ];
      state = merged;
    } catch (_) {
      // 索引损坏时保留当前状态，不覆盖已有任务
    }
  }

  /// 加入下载队列。仅下载音频轨（DASH audio），quality 可为 auto / hires / standard / `id:<id>`。
  Future<void> downloadTrack(
    Track track, {
    String quality = 'auto',
    bool purify = true,
  }) async {
    await _awaitInitIfRunning();
    final existing = state.where((t) => t.track.id == track.id);
    if (existing.any((t) =>
        t.status == DownloadStatus.queued ||
        t.status == DownloadStatus.downloading ||
        t.status == DownloadStatus.done)) {
      return;
    }
    _removedIds.remove(track.id);
    // 不清 _canceled：删除后立刻重加时，旧任务的取消信号必须保留，
    // 否则旧任务会下完并把新排队任务标成 done（新音质永不执行）。
    // _runTask 开头会清，队列串行保证那时旧任务已结束。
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
    // queued 任务也落盘：重启后恢复为 paused，不会丢任务只剩残片。
    try {
      await _saveIndex();
    } catch (_) {}
    _processQueue();
  }

  Future<void> togglePause(String trackId) async {
    final index = state.indexWhere((t) => t.track.id == trackId);
    if (index < 0) return;
    final task = state[index];
    if (task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.queued) {
      // 立即更新 UI 状态，不等下一个数据块；_paused 标记让正在
      // 下载的任务在下一个数据块（或净化/封面阶段检查点）停下。
      // queued 任务转 paused 后 _processQueue 不会再选中它。
      _paused.add(trackId);
      _replace(trackId, task.copyWith(status: DownloadStatus.paused));
      try {
        await _saveIndex();
      } catch (_) {}
      return;
    }
    if (task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed) {
      _paused.remove(trackId);
      // 净化/封面阶段暂停的任务文件已经完整落盘：继续时直接标 done，
      // 不用重新下载一遍。
      final filePath = task.filePath;
      if (task.status == DownloadStatus.paused &&
          task.progress >= 1 &&
          filePath != null &&
          await File(filePath).exists()) {
        _replace(
          trackId,
          task.copyWith(status: DownloadStatus.done, clearError: true),
        );
        try {
          await _saveIndex();
        } catch (_) {}
        return;
      }
      // 同上不清 _canceled，理由见 downloadTrack。
      _replace(trackId, task.copyWith(status: DownloadStatus.queued, clearError: true));
      try {
        await _saveIndex();
      } catch (_) {}
      _processQueue();
    }
  }

  Future<void> deleteTask(String trackId) async {
    await _awaitInitIfRunning();
    final idx = state.indexWhere((t) => t.track.id == trackId);
    final task = idx >= 0 ? state[idx] : null;
    _paused.remove(trackId);
    _canceled.add(trackId);
    _removedIds.add(trackId);
    if (mounted) {
      state = [for (final t in state) if (t.track.id != trackId) t];
    }
    try {
      final dir = await _ensureDir();
      // 删除期间用户又把同一首加回队列：共享的残片/meta 不要删，
      // 新任务可以续传或覆盖；只清理旧任务独占的已完成文件。
      final reAdded = state.any((t) => t.track.id == trackId);
      await _deleteTaskFiles(dir, trackId, task, includeSharedArtifacts: !reAdded);
      await _saveIndex();
    } catch (_) {}
  }

  Future<Directory> _ensureDir() async {
    final existing = _dir;
    if (existing != null) {
      if (!await existing.exists()) await existing.create(recursive: true);
      return existing;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  static String _safeName(String trackId) =>
      trackId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  static String _stripExtension(String path) {
    final idx = path.lastIndexOf('.');
    final slash = path.replaceAll('\\', '/').lastIndexOf('/');
    return idx > slash ? path.substring(0, idx) : path;
  }

  /// 精确清理一个任务的文件：音频本体、同名封面/歌词、meta 目录里的
  /// 封面/歌词、以及该任务的 .part 残片和残片元数据。
  /// 只按完整文件名 / 带分隔符的前缀匹配，绝不用 contains 子串匹配——
  /// 否则删 p1 会误删 p10（safeName 是 p10 文件名的子串）。
  /// 其他任务仍在引用的文件一律跳过。
  Future<void> _deleteTaskFiles(
    Directory dir,
    String trackId,
    DownloadTask? task, {
    bool includeSharedArtifacts = true,
  }) async {
    final safeName = _safeName(trackId);
    final remaining = state.where((t) => t.track.id != trackId).toList();
    final referencedPaths =
        remaining.map((t) => t.filePath).whereType<String>().toSet();
    final referencedBases = referencedPaths.map(_stripExtension).toSet();
    // 极少数情况下不同 trackId 清洗后 safeName 相同，此时残片/meta 是共享的。
    final safeNameShared =
        remaining.any((t) => _safeName(t.track.id) == safeName);

    final candidates = <String>{};
    final filePath = task?.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      candidates.add(filePath);
      final base = _stripExtension(filePath);
      candidates.add('$base.jpg');
      candidates.add('$base.lrc');
    }
    if (includeSharedArtifacts && !safeNameShared) {
      // 未净化命名的音频本体与同名附件（任务未完成/索引丢失时也可能存在）
      for (final ext in const ['.m4a', '.flac']) {
        candidates.add('${dir.path}/$safeName$ext');
      }
      candidates.add('${dir.path}/$safeName.jpg');
      candidates.add('${dir.path}/$safeName.lrc');
      candidates.add('${dir.path}/meta/$safeName.jpg');
      candidates.add('${dir.path}/meta/$safeName.lrc');
      // 残片：文件名必须以「safeName.」开头且以 .part / .part.json 结尾，
      // 点号分隔保证 p1 不会匹配到 p10 的残片。
      try {
        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final name = _basename(entity.path);
          if (name.startsWith('$safeName.') &&
              (name.endsWith('.part') || name.endsWith('.part.json'))) {
            candidates.add(entity.path);
          }
        }
      } catch (_) {}
    }

    for (final path in candidates) {
      if (referencedPaths.contains(path)) continue;
      // 同名封面/歌词可能被另一个任务（同名不同扩展名）共用
      final lower = path.toLowerCase();
      if ((lower.endsWith('.jpg') || lower.endsWith('.lrc')) &&
          referencedBases.contains(_stripExtension(path))) {
        continue;
      }
      await _deleteFileQuietly(File(path));
    }
  }

  Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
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
    Directory? dir;
    File? partFile;
    File? partMetaFile;
    File? completedFile;
    try {
      final stream = await _source.resolveStream(track, qualityPreference: task.quality);
      if (_canceled.contains(track.id)) throw const _DownloadCanceled();
      dir = await _ensureDir();
      final safeName = _safeName(track.id);
      final ext = stream.extension;
      partFile = File('${dir.path}/$safeName$ext.part');
      partMetaFile = File('${dir.path}/$safeName$ext.part.json');
      final result = await _downloadToPart(
        task: task,
        stream: stream,
        partFile: partFile,
        partMetaFile: partMetaFile,
      );
      if (result.paused) {
        _replace(
          track.id,
          task.copyWith(
            status: DownloadStatus.paused,
            receivedBytes: result.received,
            totalBytes: result.total,
            progress:
                result.total > 0 ? (result.received / result.total).clamp(0.0, 1.0) : 0,
          ),
        );
        try {
          await _saveIndex();
        } catch (_) {}
        return;
      }
      if (_canceled.contains(track.id)) throw const _DownloadCanceled();
      final received = result.received;
      var finalFile = File('${dir.path}/$safeName$ext');
      if (await finalFile.exists()) {
        final referencedByOther = state.any(
            (t) => t.track.id != track.id && t.filePath == finalFile.path);
        if (referencedByOther) {
          // 同名文件属于其他任务，不能删，换一个不冲突的名字。
          finalFile = _uniqueFile(dir, safeName, ext);
        } else {
          await finalFile.delete();
        }
      }
      await partFile.rename(finalFile.path);
      completedFile = finalFile;
      await _deleteFileQuietly(partMetaFile);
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
                completedFile = target;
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
      // 下载/净化期间任务被删除：文件已经落盘，必须清掉而不是留孤儿，
      // 也不能把已删除的任务重新标成 done。
      if (_canceled.contains(track.id) ||
          !state.any((t) => t.track.id == track.id)) {
        throw const _DownloadCanceled();
      }
      // 净化/下封面阶段按了暂停：文件已完整落盘，转 paused 而不是
      // 吞掉暂停标记照常标 done。继续时 togglePause 会直接标 done。
      if (_paused.contains(track.id)) {
        _replace(
          track.id,
          DownloadTask(
            track: doneTrack,
            status: DownloadStatus.paused,
            progress: 1,
            receivedBytes: received,
            totalBytes: received,
            filePath: doneFile.path,
            format: ext.replaceFirst('.', '').toUpperCase(),
            quality: task.quality,
            qualityLabel: stream.qualityLabel,
          ),
        );
        try {
          await _saveIndex();
        } catch (_) {}
        return;
      }
      _paused.remove(track.id);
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
      try {
        await _saveIndex();
      } catch (_) {
        // 索引保存失败不把已下载完成的文件翻成 failed
      }
    } on _DownloadCanceled {
      await _cleanupCanceled(dir, track.id, partFile, partMetaFile, completedFile);
      return;
    } catch (error) {
      if (_canceled.contains(track.id)) {
        await _cleanupCanceled(dir, track.id, partFile, partMetaFile, completedFile);
        return;
      }
      final current = state.where((t) => t.track.id == track.id);
      final base = current.isEmpty ? task : current.first;
      _replace(
        track.id,
        base.copyWith(status: DownloadStatus.failed, error: error.toString()),
      );
      try {
        await _saveIndex();
      } catch (_) {}
    }
  }

  /// 任务被删除（取消）后的兜底清理：残片、残片元数据、已落盘但未标
  /// done 的文件及同名附件一起清掉，不留孤儿；其他任务引用的文件不动。
  Future<void> _cleanupCanceled(
    Directory? dir,
    String trackId,
    File? partFile,
    File? partMetaFile,
    File? completedFile,
  ) async {
    try {
      final directory = dir ?? await _ensureDir();
      // 删除后立刻重加了同一首：残片/meta/共享产物是新任务的
      // （新任务可能正在续传同一个 .part），一律不动；
      // 只清理旧任务独占的已落盘文件及其同名附件。
      final reAdded = state.where((t) => t.track.id == trackId).toList();
      if (reAdded.isNotEmpty) {
        final completed = completedFile;
        if (completed != null) {
          final referencedPaths = state
              .map((t) => t.filePath)
              .whereType<String>()
              .toSet();
          final referencedBases = referencedPaths.map(_stripExtension).toSet();
          if (!referencedPaths.contains(completed.path)) {
            await _deleteFileQuietly(completed);
          }
          final base = _stripExtension(completed.path);
          if (!referencedBases.contains(base)) {
            await _deleteFileQuietly(File('$base.jpg'));
            await _deleteFileQuietly(File('$base.lrc'));
          }
        }
        return;
      }
      final ghost = completedFile == null
          ? null
          : DownloadTask(
              track: Track(id: trackId, sourceId: '', title: '', artist: ''),
              status: DownloadStatus.downloading,
              progress: 0,
              receivedBytes: 0,
              totalBytes: 0,
              filePath: completedFile.path,
            );
      await _deleteTaskFiles(directory, trackId, ghost);
      // 清理期间用户又把同一首加了回来：残片归新任务，别删。
      if (state.any((t) => t.track.id == trackId)) return;
      if (partFile != null) await _deleteFileQuietly(partFile);
      if (partMetaFile != null) await _deleteFileQuietly(partMetaFile);
    } catch (_) {}
  }

  /// 把音频流下载到 .part 残片文件，带完整性与续传校验：
  /// - 残片旁有元数据（音质/编码/总长），与本次解析的流不一致
  ///   （换了音质、旧版无元数据残片等）就清掉重下，绝不拼接不同音质；
  /// - 206 必须带合法 Content-Range 且起点/总长与请求一致，
  ///   不合法或 416 时清残片从头重下一次，不会永久卡死；
  /// - 流结束时字节数与声明总长不一致（截断/多发）不算完成，
  ///   截断保留残片可续传，多发清掉残片；
  /// - 总长未知（无 Content-Length / 非 identity 编码）时只能校验非空。
  Future<({int received, int total, bool paused})> _downloadToPart({
    required DownloadTask task,
    required StreamInfo stream,
    required File partFile,
    required File partMetaFile,
  }) async {
    final track = task.track;
    final safeName = _safeName(track.id);
    await _deleteStaleParts(partFile, partMetaFile, safeName, track.id);
    final resume = await _validatedResume(partFile, partMetaFile, track, stream);
    var resumeOffset = resume.offset;
    var knownTotal = resume.total;
    if (resumeOffset > 0 && knownTotal > 0 && resumeOffset == knownTotal) {
      // 上次已下完但没来得及改名，残片长度与元数据总长一致，直接完成。
      return (received: resumeOffset, total: knownTotal, paused: false);
    }

    var restarted = false;
    while (true) {
      // CDN 只给 UA/Referer 等必要头：剥掉任何 Cookie（防御性，
      // 即使上游 StreamInfo 误带登录 Cookie 也不发给 CDN）。
      final headers = <String, String>{
        for (final entry in stream.headers.entries)
          if (entry.key.toLowerCase() != 'cookie' &&
              entry.key.toLowerCase() != 'range')
            entry.key: entry.value,
        'Accept-Encoding': 'identity',
        if (resumeOffset > 0) 'Range': 'bytes=$resumeOffset-',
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
      if (body == null) {
        throw BilibiliDownloadException('HTTP $code');
      }
      if (code == 416) {
        await _discardBody(body);
        if (resumeOffset > 0 && !restarted) {
          // 残片已超出服务器文件范围（文件已换/残片损坏）：清残片重下。
          restarted = true;
          await _deleteFileQuietly(partFile);
          await _writePartMeta(partMetaFile, track, stream, total: 0);
          resumeOffset = 0;
          knownTotal = 0;
          continue;
        }
        throw const BilibiliDownloadException('HTTP 416');
      }
      if (code != 200 && code != 206) {
        await _discardBody(body);
        throw BilibiliDownloadException('HTTP $code');
      }

      final encoding =
          (response.headers.value('content-encoding') ?? '').trim().toLowerCase();
      final identityEncoding = encoding.isEmpty || encoding == 'identity';
      final contentLength =
          int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
      int startOffset;
      int total;
      int? rangeEnd;
      if (code == 206) {
        final range = _parseContentRange(response.headers.value('content-range'));
        // 总长必须是具体数字（不能是 *）：否则无法确认文件是否下完，
        // 服务器只回一段子范围时会被误标完成。
        final rangeValid = identityEncoding &&
            range != null &&
            range.total != null &&
            range.start == resumeOffset &&
            range.end >= range.start &&
            range.end < range.total! &&
            (contentLength <= 0 ||
                contentLength == range.end - range.start + 1) &&
            (knownTotal <= 0 || range.total == knownTotal);
        if (!rangeValid) {
          await _discardBody(body);
          if (resumeOffset > 0 && !restarted) {
            restarted = true;
            await _deleteFileQuietly(partFile);
            await _writePartMeta(partMetaFile, track, stream, total: 0);
            resumeOffset = 0;
            knownTotal = 0;
            continue;
          }
          throw const BilibiliDownloadException('服务器返回的续传范围不正确，请重试');
        }
        startOffset = range.start;
        rangeEnd = range.end;
        total = range.total!;
      } else {
        // 200：服务器忽略了 Range，从头写（截断残片），不会拼接。
        startOffset = 0;
        total = identityEncoding ? contentLength : 0;
      }
      if (total > 0) {
        knownTotal = total;
        await _writePartMeta(partMetaFile, track, stream, total: total);
      }

      final sink = partFile.openWrite(
        mode: startOffset > 0 ? FileMode.append : FileMode.write,
      );
      var sinkClosed = false;
      Future<void> closeSink() async {
        if (sinkClosed) return;
        sinkClosed = true;
        await sink.flush();
        await sink.close();
      }

      var received = startOffset;
      var lastUpdate = DateTime.now();
      try {
        await for (final chunk in body.stream) {
          if (_canceled.contains(track.id)) {
            throw const _DownloadCanceled();
          }
          if (_paused.contains(track.id)) {
            await closeSink();
            return (received: received, total: total, paused: true);
          }
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && received > total) {
            await closeSink();
            await _deleteFileQuietly(partFile);
            await _deleteFileQuietly(partMetaFile);
            throw const BilibiliDownloadException('下载数据超出声明长度，已清除残片，请重试');
          }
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
      } finally {
        await closeSink();
      }

      final actualBytes = await partFile.exists() ? await partFile.length() : 0;
      if (actualBytes != received) {
        throw BilibiliDownloadException(
            '下载写入不完整（$actualBytes/$received 字节），重试可续传');
      }
      if (received <= 0) {
        await _deleteFileQuietly(partFile);
        await _deleteFileQuietly(partMetaFile);
        throw const BilibiliDownloadException('下载内容为空，请重试');
      }
      if (total > 0 && received < total &&
          rangeEnd != null &&
          received == rangeEnd + 1) {
        // 服务器只回了一段子范围且已完整收到：自动接着请求下一段。
        // 每段都至少前进 1 字节，不会死循环。
        resumeOffset = received;
        continue;
      }
      if (total > 0 && received != total) {
        // 截断：绝不标完成，保留残片和元数据，重试时续传。
        throw BilibiliDownloadException(
            '下载不完整（$received/$total 字节），重试可续传');
      }
      return (received: received, total: total, paused: false);
    }
  }

  /// 清掉同一任务其他扩展名的旧残片（换音质后遗留），不留孤儿。
  /// safeName 与其他任务共享时跳过，避免误删别人的残片。
  Future<void> _deleteStaleParts(
    File partFile,
    File partMetaFile,
    String safeName,
    String trackId,
  ) async {
    final shared = state.any(
        (t) => t.track.id != trackId && _safeName(t.track.id) == safeName);
    if (shared) return;
    try {
      await for (final entity in partFile.parent.list()) {
        if (entity is! File) continue;
        if (entity.path == partFile.path || entity.path == partMetaFile.path) {
          continue;
        }
        final name = _basename(entity.path);
        if (name.startsWith('$safeName.') &&
            (name.endsWith('.part') || name.endsWith('.part.json'))) {
          await _deleteFileQuietly(entity);
        }
      }
    } catch (_) {}
  }

  /// 校验残片能否续传：元数据必须与本次流的音质/编码一致，
  /// 否则清残片从头下。返回可续传偏移与已知总长（0 表示未知）。
  Future<({int offset, int total})> _validatedResume(
    File partFile,
    File partMetaFile,
    Track track,
    StreamInfo stream,
  ) async {
    if (!await partFile.exists()) {
      await _writePartMeta(partMetaFile, track, stream, total: 0);
      return (offset: 0, total: 0);
    }
    final length = await partFile.length();
    if (length <= 0) {
      await _writePartMeta(partMetaFile, track, stream, total: 0);
      return (offset: 0, total: 0);
    }
    Map<String, dynamic>? meta;
    try {
      final decoded = jsonDecode(await partMetaFile.readAsString());
      if (decoded is Map) meta = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    final matches = meta != null &&
        meta['trackId'] == track.id &&
        meta['qualityId'] == stream.qualityId &&
        meta['codecs'] == stream.codecs &&
        meta['mimeType'] == stream.mimeType &&
        meta['extension'] == stream.extension;
    final metaTotal = meta?['totalBytes'];
    final total = metaTotal is num ? metaTotal.toInt() : 0;
    if (!matches || (total > 0 && length > total)) {
      await _deleteFileQuietly(partFile);
      await _writePartMeta(partMetaFile, track, stream, total: 0);
      return (offset: 0, total: 0);
    }
    return (offset: length, total: total);
  }

  Future<void> _writePartMeta(
    File partMetaFile,
    Track track,
    StreamInfo stream, {
    required int total,
  }) async {
    try {
      await partMetaFile.writeAsString(
        jsonEncode({
          'trackId': track.id,
          'qualityId': stream.qualityId,
          'bandwidth': stream.bandwidth,
          'codecs': stream.codecs,
          'mimeType': stream.mimeType,
          'extension': stream.extension,
          'totalBytes': total,
        }),
        flush: true,
      );
    } catch (_) {}
  }

  ({int start, int end, int? total})? _parseContentRange(String? header) {
    if (header == null) return null;
    final match =
        RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(header.trim());
    if (match == null) return null;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    if (start == null || end == null) return null;
    final totalText = match.group(3)!;
    return (
      start: start,
      end: end,
      total: totalText == '*' ? null : int.tryParse(totalText),
    );
  }

  Future<void> _discardBody(ResponseBody body) async {
    try {
      final subscription = body.stream.listen((_) {}, onError: (Object _) {});
      await subscription.cancel();
    } catch (_) {}
  }

  /// 下载封面（jpg）和歌词（lrc）。放在 `downloads/meta/<id>.jpg|lrc`，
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
    final baseNoExt = _stripExtension(audioFile.path);
    // 同名封面/歌词若被其他任务引用为音频文件，不能覆盖。
    final referencedPaths = state
        .where((t) => t.track.id != track.id)
        .map((t) => t.filePath)
        .whereType<String>()
        .toSet();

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
          if (sibling.path != metaCover.path &&
              !referencedPaths.contains(sibling.path)) {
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
          if (sibling.path != metaLrc.path &&
              !referencedPaths.contains(sibling.path)) {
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
    // 其他任务已引用的路径也算占用：即使文件暂时不在磁盘上，
    // 也不能把新文件改名到那个路径上，否则两个任务会共用一个文件，
    // 删一个就会误删另一个。
    final referenced = state
        .map((t) => t.filePath)
        .whereType<String>()
        .where((path) => current == null || path != current.path)
        .toSet();
    var name = base;
    var file = File('${dir.path}/$name$ext');
    var n = 2;
    while ((file.existsSync() || referenced.contains(file.path)) &&
        (current == null || file.path != current.path)) {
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
        // 同名封面/歌词跟着一起改名，否则旧同名文件成孤儿、
        // 新文件名又没有封面歌词。被其他任务共用的同名文件不动。
        final otherBases = state
            .where((t) => t.track.id != task.track.id)
            .map((t) => t.filePath)
            .whereType<String>()
            .map(_stripExtension)
            .toSet();
        if (!otherBases.contains(_stripExtension(oldPath))) {
          for (final siblingExt in const ['.jpg', '.lrc']) {
            final oldSibling = File('${_stripExtension(oldPath)}$siblingExt');
            final newSibling = File('${_stripExtension(target.path)}$siblingExt');
            try {
              if (await oldSibling.exists() && !await newSibling.exists()) {
                await oldSibling.rename(newSibling.path);
              }
            } catch (_) {}
          }
        }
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
    await _awaitInitIfRunning();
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

  /// 串行化索引保存：并发保存共用同一个 tmp 文件会互相踩踏，
  /// 且旧快照可能后写覆盖新快照（例如把已删除任务写回索引）。
  /// 每次保存执行时才读取当前 state，快照永远是最新的。
  Future<void> _saveIndex() async {
    // init 完成前 state 里还没有已恢复任务，此时落盘会把它们
    // 从索引里抹掉。等恢复完成再排队保存，快照在执行时读取。
    await _awaitInitIfRunning();
    final run = _saveChain.then((_) => _saveIndexNow());
    _saveChain = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _saveIndexNow() async {
    Directory dir;
    try {
      dir = await _ensureDir();
    } catch (_) {
      return;
    }
    // 全部任务都落盘：done 带 filePath，未完成任务带 status/进度，
    // 重启后恢复为 paused。downloading 落盘为 paused（进程死了
    // 下载不可能还在进行）。旧版读新索引时没有 status 处理，
    // 会因 filePath 为空跳过未完成条目，向后兼容。
    final payload = state
        .map((t) => {
              'track': t.track.toJson(),
              'status': t.status == DownloadStatus.downloading
                  ? DownloadStatus.paused.name
                  : t.status.name,
              'progress': t.progress,
              'receivedBytes': t.receivedBytes,
              'totalBytes': t.totalBytes,
              'filePath': t.filePath,
              'error': t.error,
              'format': t.format,
              'quality': t.quality,
              'qualityLabel': t.qualityLabel,
            })
        .toList();
    final tmp = File('${dir.path}/index.json.tmp');
    // flush 落盘后再删旧索引 rename：崩溃窗口里 tmp 是完整的，
    // init 时 index.json 不存在会兜底读 tmp。
    await tmp.writeAsString(jsonEncode(payload), flush: true);
    // Windows 上 rename 不覆盖已存在目标：先删旧索引（已串行化，无并发）。
    final indexFile = File('${dir.path}/index.json');
    if (await indexFile.exists()) await indexFile.delete();
    await tmp.rename(indexFile.path);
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
