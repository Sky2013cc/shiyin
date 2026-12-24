import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin/core/models/track.dart';
import 'package:shiyin/core/util/song_purifier.dart';
import 'package:shiyin/features/library/playlist_controller.dart';

Track _track(String rawTitle, {String? uploader}) => Track(
      id: 'bilibili:BV1:p1',
      sourceId: 'bilibili',
      title: rawTitle,
      artist: '',
      rawTitle: rawTitle,
      uploader: uploader,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('song purifier rules', () {
    test('extracts title and artist from "song - artist"', () {
      final info = purifyByRules(_track('晴天 - 周杰伦_哔哩哔哩_bilibili'));
      expect(info.title, '晴天');
      expect(info.artist, '周杰伦');
    });

    test('leaves artist empty when title has no artist info', () {
      final info = purifyByRules(_track('【MV】治愈纯音乐 钢琴版 高音质', uploader: '音乐搬运工'));
      expect(info.artist, '');
      expect(info.title, isNotEmpty);
      expect(info.title.contains('哔哩哔哩'), isFalse);
    });

    test('strips bilibili noise and bracket tags', () {
      final info = purifyByRules(_track('【官方MV】夜曲 - 周杰伦_哔哩哔哩_bilibili'));
      expect(info.title, '夜曲');
      expect(info.artist, '周杰伦');
    });

    test('builds filename without artist separator when artist empty', () {
      expect(buildPurifiedBaseName(const SongInfo('纯音乐', '')), '纯音乐');
      expect(buildPurifiedBaseName(const SongInfo('夜曲', '周杰伦')), '夜曲 - 周杰伦');
    });
  });

  group('playlist controller', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('create, add, dedupe, remove', () async {
      final controller = PlaylistController();
      await controller.restore();
      final playlist = await controller.create('通勤');
      expect(controller.state.length, 1);
      final track = _track('夜曲 - 周杰伦');
      expect(await controller.addTrack(playlist.id, track), isTrue);
      expect(await controller.addTrack(playlist.id, track), isFalse);
      expect(controller.state.first.tracks.length, 1);
      expect(await controller.removeTrack(playlist.id, track.id), isTrue);
      expect(controller.state.first.tracks, isEmpty);
      await controller.rename(playlist.id, '学习');
      expect(controller.state.first.name, '学习');
      expect(await controller.delete(playlist.id), isTrue);
      expect(controller.state, isEmpty);
    });
  });
}
