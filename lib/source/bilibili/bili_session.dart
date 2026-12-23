import 'dart:convert';

class BiliSession {
  final String sessData;
  final String biliJct;
  final String dedeUserId;
  final String refreshToken;
  final String cookie;
  final String imgKey;
  final String subKey;

  const BiliSession({
    this.sessData = '',
    this.biliJct = '',
    this.dedeUserId = '',
    this.refreshToken = '',
    this.cookie = '',
    this.imgKey = '',
    this.subKey = '',
  });

  static const empty = BiliSession();

  bool get isLoggedIn => sessData.isNotEmpty && biliJct.isNotEmpty && dedeUserId.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'sessData': sessData,
        'biliJct': biliJct,
        'dedeUserId': dedeUserId,
        'refreshToken': refreshToken,
        'cookie': cookie,
        'imgKey': imgKey,
        'subKey': subKey,
      };

  factory BiliSession.fromJson(Map<String, dynamic> json) => BiliSession(
        sessData: json['sessData'] as String? ?? '',
        biliJct: json['biliJct'] as String? ?? '',
        dedeUserId: json['dedeUserId'] as String? ?? '',
        refreshToken: json['refreshToken'] as String? ?? '',
        cookie: json['cookie'] as String? ?? '',
        imgKey: json['imgKey'] as String? ?? '',
        subKey: json['subKey'] as String? ?? '',
      );

  String encode() => jsonEncode(toJson());

  factory BiliSession.decode(String raw) {
    try {
      return BiliSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return empty;
    }
  }

  BiliSession copyWith({
    String? sessData,
    String? biliJct,
    String? dedeUserId,
    String? refreshToken,
    String? cookie,
    String? imgKey,
    String? subKey,
  }) {
    return BiliSession(
      sessData: sessData ?? this.sessData,
      biliJct: biliJct ?? this.biliJct,
      dedeUserId: dedeUserId ?? this.dedeUserId,
      refreshToken: refreshToken ?? this.refreshToken,
      cookie: cookie ?? this.cookie,
      imgKey: imgKey ?? this.imgKey,
      subKey: subKey ?? this.subKey,
    );
  }
}
