/// B 站账号资料与大会员状态。
class BiliUserInfo {
  final int mid;
  final String name;
  final String face;
  final int level;

  /// 0 非大会员 / 1 月度 / 2 年度
  final int vipType;

  /// 0 正常 / 1 过期
  final int vipStatus;

  const BiliUserInfo({
    this.mid = 0,
    this.name = '',
    this.face = '',
    this.level = 0,
    this.vipType = 0,
    this.vipStatus = 0,
  });

  bool get isVip => vipType > 0 && vipStatus == 0;

  String get vipLabel {
    if (!isVip) return '未开通大会员';
    return vipType >= 2 ? '年度大会员' : '月度大会员';
  }
}
