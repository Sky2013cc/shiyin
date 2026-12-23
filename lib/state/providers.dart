import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/lyrics/lyrics_provider.dart';
import '../core/source/source_api.dart';
import '../core/source/source_registry.dart';
import '../features/downloads/download_controller.dart';
import '../lyrics/bili_lyrics_provider.dart';
import '../lyrics/lrclib_provider.dart';
import '../source/bilibili/bili_auth.dart';
import '../source/bilibili/bili_client.dart';
import '../source/bilibili/bili_session.dart';
import '../source/bilibili/bili_source.dart';
import 'session_controller.dart';
import 'settings_controller.dart';

final biliClientProvider = Provider<BiliClient>((ref) => BiliClient());

final biliAuthProvider = Provider<BiliAuth>((ref) {
  return BiliAuth(ref.read(biliClientProvider));
});

final biliSourceProvider = Provider<BiliSource>((ref) {
  return BiliSource(ref.read(biliClientProvider));
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, BiliSession>((ref) {
  final controller = SessionController(ref.read(biliClientProvider));
  controller.restore();
  return controller;
});

final sourceRegistryProvider = Provider<SourceRegistry>((ref) {
  final registry = SourceRegistry();
  registry.register(ref.read(biliSourceProvider));
  return registry;
});

final primarySourceProvider = Provider<MusicSource>((ref) {
  return ref.read(sourceRegistryProvider).primary(capability: SourceCapability.home)!;
});

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  final service = LyricsService();
  service.register(BiliSubtitleLyricsProvider(ref.read(biliSourceProvider)));
  service.register(LrclibProvider());
  return service;
});

final downloadControllerProvider =
    StateNotifierProvider<DownloadController, List<DownloadTask>>((ref) {
  final controller = DownloadController(ref.read(biliSourceProvider));
  controller.init();
  return controller;
});

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, String>((ref) {
  final controller = SettingsController(ref.read(biliSourceProvider));
  controller.restore();
  return controller;
});
