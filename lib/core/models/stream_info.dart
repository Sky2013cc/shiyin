class StreamInfo {
  final String url;
  final List<String> backupUrls;
  final Map<String, String> headers;
  final int bandwidth;
  final int qualityId;
  final String qualityLabel;
  final DateTime? expiresAt;
  final String codecs;
  final String mimeType;
  final String extension;

  const StreamInfo({
    required this.url,
    this.backupUrls = const [],
    this.headers = const {},
    required this.bandwidth,
    required this.qualityId,
    required this.qualityLabel,
    this.expiresAt,
    this.codecs = '',
    this.mimeType = '',
    this.extension = '.m4a',
  });
}
