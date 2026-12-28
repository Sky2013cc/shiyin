import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin/state/update_controller.dart';

void main() {
  group('compareUpdateVersions', () {
    test('核心版本大小', () {
      expect(compareUpdateVersions('v0.9.2', '0.9.1+11'), greaterThan(0));
      expect(compareUpdateVersions('0.9.1', '0.9.2'), lessThan(0));
      expect(compareUpdateVersions('1.0.0', '0.99.99'), greaterThan(0));
      expect(compareUpdateVersions('v1.2.3', '1.2.3'), 0);
    });

    test('只 bump build 号也算新版本', () {
      expect(compareUpdateVersions('v0.9.1+12', '0.9.1+11'), greaterThan(0));
      expect(compareUpdateVersions('v0.9.1+11', '0.9.1+12'), lessThan(0));
      expect(compareUpdateVersions('v0.9.1+11', '0.9.1+11'), 0);
    });

    test('缺省 build 按 0，核心版本优先于 build', () {
      expect(compareUpdateVersions('v0.9.1', '0.9.1+11'), lessThan(0));
      expect(compareUpdateVersions('v0.9.2', '0.9.1+99'), greaterThan(0));
    });

    test('预发布版小于同核心正式版', () {
      expect(compareUpdateVersions('v1.0.0-beta', '1.0.0'), lessThan(0));
      expect(compareUpdateVersions('v1.0.0-beta.2', '1.0.0-beta.10'), lessThan(0));
    });

    test('段数不齐时补 0', () {
      expect(compareUpdateVersions('v1.2', '1.2.0'), 0);
      expect(compareUpdateVersions('v1.2.1', '1.2'), greaterThan(0));
    });

    test('大写 V 前缀与首尾空白可容忍', () {
      expect(compareUpdateVersions(' V1.2.3 ', '1.2.3'), 0);
      expect(compareUpdateVersions('V2.0.0', 'v1.9.9'), greaterThan(0));
    });

    test('非法 tag 不抛异常，按 0 段处理且不误报新版本', () {
      expect(compareUpdateVersions('', '0.0.0'), 0);
      expect(compareUpdateVersions('abc', '0.0.0'), 0);
      expect(compareUpdateVersions('v', '0.0.0'), 0);
      expect(compareUpdateVersions('garbage', '0.9.1+11'), lessThan(0));
      expect(compareUpdateVersions('v1.2.x', '1.2.0'), 0);
      expect(compareUpdateVersions('v1..2', '1.0.2'), 0);
    });

    test('build 号带点时取首段数字', () {
      expect(compareUpdateVersions('v0.9.1+12.1', '0.9.1+12'), 0);
      expect(compareUpdateVersions('v0.9.1+13.0', '0.9.1+12.9'),
          greaterThan(0));
      expect(compareUpdateVersions('v0.9.1+abc', '0.9.1'), 0);
    });

    test('预发布优先于 build：beta+大 build 仍小于正式版', () {
      expect(compareUpdateVersions('v1.0.0-beta+99', '1.0.0+1'), lessThan(0));
      expect(compareUpdateVersions('v1.0.0-beta+2', '1.0.0-beta+1'),
          greaterThan(0));
    });

    test('预发布段数不齐与数字/字母混合比较', () {
      expect(compareUpdateVersions('v1.0.0-alpha', '1.0.0-alpha.1'),
          lessThan(0));
      expect(compareUpdateVersions('v1.0.0-rc.1', '1.0.0-beta.9'),
          greaterThan(0));
    });
  });

  group('parseAssetSha256', () {
    final hex = 'a' * 64;

    test('解析 GitHub digest 字段', () {
      expect(parseAssetSha256({'digest': 'sha256:$hex'}), hex);
      expect(parseAssetSha256({'digest': 'sha256:${hex.toUpperCase()}'}), hex);
    });

    test('解析直接给出的 sha256 字段', () {
      expect(parseAssetSha256({'sha256': hex}), hex);
    });

    test('缺失或格式不对时返回 null，不编造', () {
      expect(parseAssetSha256({}), isNull);
      expect(parseAssetSha256({'digest': 'sha256:xyz'}), isNull);
      expect(parseAssetSha256({'digest': 'md5:$hex'}), isNull);
      expect(parseAssetSha256({'sha256': 'abc'}), isNull);
    });
  });

  group('selectAndroidApkAssetName', () {
    const assets = [
      'app-armeabi-v7a-release.apk',
      'app-arm64-v8a-release.apk',
      'app-x86_64-release.apk',
      'shiyin-windows-x64.zip',
    ];

    test('按本机 ABI 选包，不选错架构', () {
      expect(selectAndroidApkAssetName(assets, 'arm64-v8a'),
          'app-arm64-v8a-release.apk');
      expect(selectAndroidApkAssetName(assets, 'armeabi-v7a'),
          'app-armeabi-v7a-release.apk');
      expect(selectAndroidApkAssetName(assets, 'x86_64'),
          'app-x86_64-release.apk');
    });

    test('没有本机架构包时返回 null，而不是拿别的架构凑数', () {
      expect(selectAndroidApkAssetName(assets, 'x86'), isNull);
    });

    test('通用包可作兜底，判断不出架构时只用通用包', () {
      const withUniversal = [...assets, 'app-release.apk'];
      expect(selectAndroidApkAssetName(withUniversal, 'x86'), 'app-release.apk');
      expect(selectAndroidApkAssetName(withUniversal, null), 'app-release.apk');
      expect(selectAndroidApkAssetName(assets, null), isNull);
    });
  });
}
