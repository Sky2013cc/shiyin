import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/core/models/track.dart';
import 'package:shiyin/source/bilibili/bili_client.dart';
import 'package:shiyin/source/bilibili/bili_source.dart';

/// 不发真网络：子类覆写 getJson/getText 回放字幕接口数据。
class _FakeBiliClient extends BiliClient {
  _FakeBiliClient({required this.subtitles, required this.bodies});

  /// /x/player/wbi/v2 返回的字幕列表。
  final List<Map<String, dynamic>> subtitles;

  /// subtitle_url -> 字幕文件正文。
  final Map<String, String> bodies;

  final List<String> fetchedUrls = [];

  @override
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
    bool wbi = false,
    String baseUrl = 'https://api.bilibili.com',
  }) async {
    return {
      'data': {
        'subtitle': {'subtitles': subtitles},
      },
    };
  }

  @override
  Future<String> getText(String url,
      {Map<String, dynamic>? extraHeaders}) async {
    fetchedUrls.add(url);
    return bodies[url] ?? '';
  }
}

const _track = Track(
  id: 'bilibili:BV1:p1',
  sourceId: 'bilibili',
  title: '歌名',
  artist: '歌手',
  bvid: 'BV1',
  aid: 11,
  cid: 22,
);

String _body(List<Map<String, dynamic>> lines) =>
    jsonEncode({'body': lines});

void main() {
  group('BiliSource.fetchSubtitleLyric', () {
    test('官方字幕优先于 AI 字幕，哪怕 AI 排在前面', () async {
      final client = _FakeBiliClient(
        subtitles: [
          {'lan': 'ai-zh', 'subtitle_url': '//cdn.example.com/ai.json'},
          {'lan': 'zh-CN', 'subtitle_url': '//cdn.example.com/official.json'},
        ],
        bodies: {
          'https://cdn.example.com/ai.json':
              _body([{'from': 1.0, 'content': 'AI字幕'}]),
          'https://cdn.example.com/official.json':
              _body([{'from': 1.0, 'content': '官方字幕'}]),
        },
      );
      final lyric = await BiliSource(client).fetchSubtitleLyric(_track);
      expect(lyric!.lines.single.text, '官方字幕');
    });

    test('没有官方字幕时用 AI 字幕兜底', () async {
      final client = _FakeBiliClient(
        subtitles: [
          {'lan': 'ai-zh', 'subtitle_url': '//cdn.example.com/ai.json'},
        ],
        bodies: {
          'https://cdn.example.com/ai.json':
              _body([{'from': 1.0, 'content': 'AI字幕'}]),
        },
      );
      final lyric = await BiliSource(client).fetchSubtitleLyric(_track);
      expect(lyric!.lines.single.text, 'AI字幕');
    });

    test('http 字幕地址升级为 https 再请求', () async {
      final client = _FakeBiliClient(
        subtitles: [
          {'lan': 'zh-CN', 'subtitle_url': 'http://cdn.example.com/a.json'},
        ],
        bodies: {
          'https://cdn.example.com/a.json':
              _body([{'from': 1.0, 'content': '行'}]),
        },
      );
      await BiliSource(client).fetchSubtitleLyric(_track);
      expect(client.fetchedUrls, ['https://cdn.example.com/a.json']);
    });

    test('行按时间排序，负数/空内容/坏条目被过滤', () async {
      final client = _FakeBiliClient(
        subtitles: [
          {'lan': 'zh-CN', 'subtitle_url': '//cdn.example.com/a.json'},
        ],
        bodies: {
          'https://cdn.example.com/a.json': _body([
            {'from': 20.0, 'content': '第二句'},
            {'from': -1.0, 'content': '负时间'},
            {'from': 10.0, 'content': '第一句'},
            {'from': 15.0, 'content': '   '},
            {'content': '没时间'},
            {'from': 'bad', 'content': '坏时间'},
          ]),
        },
      );
      final lyric = await BiliSource(client).fetchSubtitleLyric(_track);
      expect(lyric!.lines.map((l) => l.text), ['第一句', '第二句']);
      expect(lyric.lines.first.time, const Duration(seconds: 10));
    });

    test('字幕文件不是 JSON（HTML 错误页）时返回 null 不抛异常', () async {
      final client = _FakeBiliClient(
        subtitles: [
          {'lan': 'zh-CN', 'subtitle_url': '//cdn.example.com/a.json'},
        ],
        bodies: {'https://cdn.example.com/a.json': '<html>404</html>'},
      );
      expect(await BiliSource(client).fetchSubtitleLyric(_track), isNull);
    });

    test('没有字幕列表时返回 null', () async {
      final client = _FakeBiliClient(subtitles: [], bodies: {});
      expect(await BiliSource(client).fetchSubtitleLyric(_track), isNull);
    });
  });
}
