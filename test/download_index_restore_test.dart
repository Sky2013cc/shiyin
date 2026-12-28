import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/core/models/stream_info.dart';
import 'package:shiyin/core/models/track.dart';
import 'package:shiyin/core/source/source_api.dart';
import 'package:shiyin/features/downloads/download_controller.dart';

class _FakeSource implements MusicSource {
  @override
  String get id => 'fake';
  @override
  String get name => 'fake';
  @override
  Set<SourceCapability> get capabilities => {};
  @override
  Future<List<Track>> search(String query, {int page = 1}) async => [];
  @override
  Future<List<HomeSection>> homeSections() async => [];
  @override
  Future<List<FavoriteFolder>> favoriteFolders() async => [];
  @override
  Future<List<Track>> favoriteTracks(String folderId, {int page = 1}) async =>
      [];
  @override
  Future<StreamInfo> resolveStream(Track track,
          {String? qualityPreference}) =>
      throw UnimplementedError();
  @override
  Future<List<Track>> expandTrack(Track track) async => [track];
  @override
  Future<List<StreamInfo>> availableStreams(Track track) async =>
      [await resolveStream(track)];
}

Map<String, dynamic> _trackJson(String id) => {
      'id': id,
      'sourceId': 'bilibili',
      'title': '歌$id',
      'artist': '歌手',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory downloadsDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shiyin_dl_test_');
    downloadsDir = Directory('${tempDir.path}/downloads');
    await downloadsDir.create(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await tempDir.delete(recursive: true);
  });

  Future<DownloadController> restoreWith(Object index,
      {bool asTmp = false}) async {
    final name = asTmp ? 'index.json.tmp' : 'index.json';
    await File('${downloadsDir.path}/$name')
        .writeAsString(index is String ? index : jsonEncode(index));
    final controller = DownloadController(_FakeSource());
    await controller.init();
    return controller;
  }

  group('下载索引恢复', () {
    test('旧索引无 status 字段按已完成恢复，文件大小为准', () async {
      final audio = File('${downloadsDir.path}/a.m4a');
      await audio.writeAsBytes(List.filled(1234, 1));
      final controller = await restoreWith([
        {'track': _trackJson('t1'), 'filePath': audio.path, 'format': '.m4a'},
      ]);
      expect(controller.state, hasLength(1));
      final task = controller.state.single;
      expect(task.status, DownloadStatus.done);
      expect(task.receivedBytes, 1234);
      expect(task.track.localPath, audio.path);
      controller.dispose();
    });

    test('未完成任务恢复为 paused 不自动开跑，进度按字节算', () async {
      final controller = await restoreWith([
        {
          'track': _trackJson('t1'),
          'status': 'downloading',
          'receivedBytes': 50,
          'totalBytes': 200,
          'error': '网络中断',
        },
        {'track': _trackJson('t2'), 'status': 'queued'},
      ]);
      expect(controller.state, hasLength(2));
      expect(controller.state.every((t) => t.status == DownloadStatus.paused),
          isTrue);
      expect(controller.state.first.progress, 0.25);
      expect(controller.state.first.error, '网络中断');
      controller.dispose();
    });

    test('坏条目逐条跳过：非 Map、无 track、空 id、文件已删、重复 id', () async {
      final audio = File('${downloadsDir.path}/ok.m4a');
      await audio.writeAsBytes([1, 2, 3]);
      final controller = await restoreWith([
        '不是Map',
        {'status': 'done'},
        {'track': _trackJson(''), 'status': 'paused'},
        {
          'track': _trackJson('gone'),
          'status': 'done',
          'filePath': '${downloadsDir.path}/不存在.m4a',
        },
        {'track': _trackJson('ok'), 'status': 'done', 'filePath': audio.path},
        {'track': _trackJson('ok'), 'status': 'paused'},
      ]);
      expect(controller.state.map((t) => t.track.id), ['ok']);
      expect(controller.state.single.status, DownloadStatus.done);
      controller.dispose();
    });

    test('index.json 缺失时兜底读 index.json.tmp（崩溃窗口）', () async {
      final controller = await restoreWith([
        {'track': _trackJson('t1'), 'status': 'paused'},
      ], asTmp: true);
      expect(controller.state.map((t) => t.track.id), ['t1']);
      controller.dispose();
    });

    test('索引整体损坏时保留空状态不抛异常', () async {
      final controller = await restoreWith('{{{不是JSON');
      expect(controller.state, isEmpty);
      controller.dispose();
    });

    test('索引不是列表时当作无任务', () async {
      final controller = await restoreWith({'unexpected': true});
      expect(controller.state, isEmpty);
      controller.dispose();
    });
  });
}
