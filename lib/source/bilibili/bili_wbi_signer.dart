import 'dart:convert';
import 'package:crypto/crypto.dart';

/// WBI 签名实现。
/// 思路参考 AprDeci/bili-music (MIT License, Copyright (c) 2026 AprDec)。
class BiliWbiSigner {
  const BiliWbiSigner._();

  static const List<int> _mixinKeyEncTab = <int>[
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
    27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
    37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4,
    22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
  ];

  static String mixinKey(String imgKey, String subKey) {
    final raw = '$imgKey$subKey';
    final buffer = StringBuffer();
    for (final index in _mixinKeyEncTab) {
      if (index >= raw.length) continue;
      buffer.write(raw[index]);
      if (buffer.length >= 32) break;
    }
    return buffer.toString();
  }

  static Map<String, dynamic> sign(
    Map<String, dynamic> query, {
    required String imgKey,
    required String subKey,
    int? timestamp,
  }) {
    final mixin = mixinKey(imgKey, subKey);
    final wts = timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final normalized = <String, String>{
      for (final entry in query.entries)
        entry.key: (entry.value?.toString() ?? '').replaceAll(RegExp(r"[!'()*]"), ''),
      'wts': wts.toString(),
    };
    final keys = normalized.keys.toList()..sort();
    final queryString = keys
        .map((key) =>
            '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(normalized[key]!)}')
        .join('&');
    final wRid = md5.convert(utf8.encode(queryString + mixin)).toString();
    return <String, dynamic>{
      ...query,
      'wts': wts,
      'w_rid': wRid,
    };
  }
}
