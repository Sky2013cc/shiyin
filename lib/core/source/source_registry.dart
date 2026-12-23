import 'source_api.dart';

class SourceRegistry {
  final Map<String, MusicSource> _sources = {};

  void register(MusicSource source) {
    _sources[source.id] = source;
  }

  MusicSource? byId(String id) => _sources[id];

  List<MusicSource> get all => _sources.values.toList(growable: false);

  MusicSource? primary({SourceCapability? capability}) {
    for (final source in _sources.values) {
      if (capability == null || source.capabilities.contains(capability)) {
        return source;
      }
    }
    return null;
  }
}
