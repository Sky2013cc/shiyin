class AiTuning {
  final String trackId;
  final String trackTitle;
  final String keyword;
  final String description;
  final List<int> gains;
  final double stereo;
  final bool echo;

  const AiTuning({
    required this.trackId,
    required this.trackTitle,
    required this.keyword,
    required this.description,
    required this.gains,
    this.stereo = 1.2,
    this.echo = false,
  });

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'trackTitle': trackTitle,
        'keyword': keyword,
        'description': description,
        'gains': gains,
        'stereo': stereo,
        'echo': echo,
      };

  factory AiTuning.fromJson(Map<String, dynamic> json, {String? trackId, String? trackTitle}) {
    final rawGains = json['gains'];
    final gains = <int>[];
    if (rawGains is List) {
      for (final g in rawGains) {
        // 与调音 prompt 声明的 -6~6 dB 对齐（以 prompt 为准）：
        // 模型越界返回时按声明范围钳制，避免实际增益超出预期。
        if (g is num) {
          gains.add(g.round().clamp(-6, 6));
        } else if (g is String) {
          gains.add((int.tryParse(g) ?? 0).clamp(-6, 6));
        } else {
          gains.add(0);
        }
        if (gains.length == 10) break;
      }
    }
    while (gains.length < 10) {
      gains.add(0);
    }
    final rawStereo = json['stereo'];
    double stereo = 1.2;
    if (rawStereo is num) {
      stereo = rawStereo.toDouble().clamp(1.0, 1.8);
    } else if (rawStereo is String) {
      stereo = (double.tryParse(rawStereo) ?? 1.2).clamp(1.0, 1.8);
    }
    return AiTuning(
      trackId: trackId ?? json['trackId'] as String? ?? '',
      trackTitle: trackTitle ?? json['trackTitle'] as String? ?? '',
      keyword: json['keyword'] as String? ?? '专属调音',
      description: json['description'] as String? ?? '',
      gains: gains,
      stereo: stereo,
      echo: json['echo'] == true,
    );
  }
}
