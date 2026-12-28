import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/core/models/track.dart';
import 'package:shiyin/lyrics/lrclib_provider.dart';

/// 不发真网络：用假 adapter 回放 LRCLIB search 的 JSON。
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.payload);
  final Object payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

LrclibProvider _provider(Object payload) {
  final dio = Dio()..httpClientAdapter = _FakeAdapter(payload);
  return LrclibProvider(dio: dio);
}

const _track = Track(
  id: 'bilibili:BV1:p1',
  sourceId: 'bilibili',
  title: '晴天',
  artist: '周杰伦',
  duration: Duration(seconds: 269),
);

Map<String, dynamic> _item({
  String trackName = '晴天',
  String artistName = '周杰伦',
  num duration = 269,
  String? synced = '[00:01.00]故事的小黄花',
  String? plain,
  bool instrumental = false,
}) =>
    {
      'trackName': trackName,
      'artistName': artistName,
      'duration': duration,
      'instrumental': instrumental,
      'syncedLyrics': synced,
      'plainLyrics': plain,
    };

void main() {
  group('LrclibProvider 匹配', () {
    test('时长最接近的候选胜出，而不是列表第一条', () async {
      final lyric = await _provider([
        _item(duration: 290, synced: '[00:01.00]Live版歌词'),
        _item(duration: 270, synced: '[00:01.00]原版歌词'),
      ]).fetch(_track);
      expect(lyric!.lines.single.text, '原版歌词');
    });

    test('时长差 >15 秒且标题不完全一致的候选被淘汰', () async {
      final lyric = await _provider([
        _item(trackName: '晴天娃娃', duration: 320),
      ]).fetch(_track);
      expect(lyric, isNull);
    });

    test('时长差大但标题完全一致时勉强保留', () async {
      final lyric = await _provider([
        _item(duration: 320, synced: '[00:01.00]长版歌词'),
      ]).fetch(_track);
      expect(lyric!.lines.single.text, '长版歌词');
    });

    test('纯音乐条目跳过', () async {
      final lyric = await _provider([
        _item(instrumental: true, synced: '[00:01.00]不该选我'),
        _item(synced: '[00:01.00]选我'),
      ]).fetch(_track);
      expect(lyric!.lines.single.text, '选我');
    });

    test('同步歌词优先于纯文本，哪怕纯文本候选分更高', () async {
      final lyric = await _provider([
        _item(duration: 269, synced: null, plain: '纯文本第一行\n纯文本第二行'),
        _item(duration: 280, synced: '[00:01.00]同步歌词'),
      ]).fetch(_track);
      expect(lyric!.synced, isTrue);
      expect(lyric.lines.single.text, '同步歌词');
    });

    test('只有纯文本时回退纯文本且标记未同步', () async {
      final lyric = await _provider([
        _item(synced: null, plain: '第一行\n\n第二行'),
      ]).fetch(_track);
      expect(lyric!.synced, isFalse);
      expect(lyric.lines.map((l) => l.text), ['第一行', '第二行']);
    });

    test('空结果/非列表返回 null', () async {
      expect(await _provider([]).fetch(_track), isNull);
      expect(await _provider({'error': 'not found'}).fetch(_track), isNull);
    });

    test('坏条目跳过不拖垮整批', () async {
      final lyric = await _provider([
        '不是Map',
        42,
        _item(synced: '[00:01.00]好条目'),
      ]).fetch(_track);
      expect(lyric!.lines.single.text, '好条目');
    });
  });
}
