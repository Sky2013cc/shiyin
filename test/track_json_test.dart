import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/core/models/track.dart';

void main() {
  group('Track extra 序列化', () {
    test('extra 往返不丢（localCover 等）', () {
      const track = Track(
        id: 'bilibili:BV1:p1',
        sourceId: 'bilibili',
        title: '歌名',
        artist: '歌手',
        extra: {'localCover': '/data/cover.jpg', 'localLyrics': '/data/a.lrc'},
      );
      final restored = Track.fromJson(
        jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>,
      );
      expect(restored.extra, track.extra);
    });

    test('extra 为空时不写字段，旧数据无 extra 时恢复为空', () {
      const track = Track(id: 'x', sourceId: 'bilibili', title: 't', artist: 'a');
      expect(track.toJson().containsKey('extra'), isFalse);

      final old = Track.fromJson({
        'id': 'bilibili:BV1:p1',
        'sourceId': 'bilibili',
        'title': '旧歌',
        'artist': '旧歌手',
      });
      expect(old.extra, isEmpty);
      expect(old.page, 1);
    });

    test('extra 里非 String 值被跳过，不拖垮整条', () {
      final track = Track.fromJson({
        'id': 'x',
        'title': 't',
        'artist': 'a',
        'extra': {'good': 'v', 'num': 42, 'nested': {'a': 1}, 'nil': null},
      });
      expect(track.extra, {'good': 'v'});
    });

    test('extra 不是 Map 时当作空', () {
      for (final bad in ['str', 42, ['a'], null]) {
        final track = Track.fromJson(
            {'id': 'x', 'title': 't', 'artist': 'a', 'extra': bad});
        expect(track.extra, isEmpty, reason: 'extra=$bad');
      }
    });
  });

  group('Track.fromJson 容错', () {
    test('数字字段容忍字符串与浮点', () {
      final track = Track.fromJson({
        'id': 'x',
        'title': 't',
        'artist': 'a',
        'aid': '12345',
        'cid': 678.9,
        'page': '2',
        'durationMs': '213000',
      });
      expect(track.aid, 12345);
      expect(track.cid, 678);
      expect(track.page, 2);
      expect(track.duration, const Duration(milliseconds: 213000));
    });

    test('坏类型字段回退默认值而不是抛异常', () {
      final track = Track.fromJson({
        'id': 123,
        'title': ['不是字符串'],
        'artist': null,
        'aid': 'abc',
        'durationMs': 'xyz',
      });
      expect(track.id, '123');
      expect(track.title, '');
      expect(track.artist, '');
      expect(track.aid, isNull);
      expect(track.duration, isNull);
      expect(track.sourceId, 'bilibili');
    });

    test('完整字段往返', () {
      const track = Track(
        id: 'bilibili:BV1:p2',
        sourceId: 'bilibili',
        title: '歌名',
        artist: '歌手',
        coverUrl: 'https://i0.hdslb.com/a.jpg',
        duration: Duration(seconds: 213),
        bvid: 'BV1',
        aid: 11,
        cid: 22,
        page: 2,
        pageTitle: '第二首',
        localPath: '/data/a.m4a',
        rawTitle: '原始标题',
        uploader: 'UP主',
      );
      final restored = Track.fromJson(
        jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>,
      );
      expect(restored.id, track.id);
      expect(restored.duration, track.duration);
      expect(restored.bvid, 'BV1');
      expect(restored.aid, 11);
      expect(restored.cid, 22);
      expect(restored.page, 2);
      expect(restored.pageTitle, '第二首');
      expect(restored.localPath, '/data/a.m4a');
      expect(restored.rawTitle, '原始标题');
      expect(restored.uploader, 'UP主');
    });
  });
}
