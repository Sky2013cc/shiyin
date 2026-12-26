import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ai/ai_service.dart';
import '../ai/ai_tuning_service.dart';
import '../core/lyrics/lyrics_provider.dart';
import '../core/source/source_api.dart';
import '../core/source/source_registry.dart';
import '../core/models/track.dart';
import '../features/ai/mood_dj_service.dart';
import '../features/downloads/download_controller.dart';
import '../features/effects/effects_controller.dart';
import '../lyrics/bili_lyrics_provider.dart';
import '../lyrics/local_lyrics_provider.dart';
import '../lyrics/lrclib_provider.dart';
import '../source/bilibili/bili_auth.dart';
import '../source/bilibili/bili_client.dart';
import '../source/bilibili/bili_session.dart';
import '../source/bilibili/bili_source.dart';
import '../source/bilibili/bili_user.dart';
import '../core/util/song_purifier.dart';
import 'history_controller.dart';
import 'bool_pref_controller.dart';
import 'session_controller.dart';
import 'theme_controller.dart';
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
  service.register(LocalLyricsProvider());
  service.register(BiliSubtitleLyricsProvider(ref.read(biliSourceProvider)));
  service.register(LrclibProvider());
  return service;
});

final downloadControllerProvider =
    StateNotifierProvider<DownloadController, List<DownloadTask>>((ref) {
  final controller = DownloadController(
    ref.read(biliSourceProvider),
    purifier: ref.read(purifierServiceProvider),
    lyrics: ref.read(lyricsServiceProvider),
  );
  controller.init();
  return controller;
});

final purifierServiceProvider = Provider<PurifierService>((ref) {
  return PurifierService(ref.read(aiServiceProvider));
});

/// 下载完成后是否自动按标题净化文件名。
final autoPurifyPrefProvider =
    StateNotifierProvider<BoolPrefController, bool>((ref) {
  final controller = BoolPrefController('auto_purify_download_v1', true);
  controller.restore();
  return controller;
});

/// 当前登录 B 站账号的头像 / 昵称 / 大会员状态。
final biliUserInfoProvider = FutureProvider.autoDispose<BiliUserInfo?>((ref) async {
  final session = ref.watch(sessionControllerProvider);
  if (!session.isLoggedIn) return null;
  return ref.read(biliSourceProvider).fetchUserInfo();
});

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, String>((ref) {
  final controller = SettingsController(ref.read(biliSourceProvider));
  controller.restore();
  return controller;
});

final effectsControllerProvider =
    StateNotifierProvider<EffectsController, EffectsState>((ref) {
  final controller = EffectsController();
  controller.restore();
  return controller;
});

final historyControllerProvider =
    StateNotifierProvider<HistoryController, List<Track>>((ref) {
  final controller = HistoryController();
  controller.restore();
  return controller;
});

final searchHistoryControllerProvider =
    StateNotifierProvider<SearchHistoryController, List<String>>((ref) {
  final controller = SearchHistoryController();
  controller.restore();
  return controller;
});

final themeControllerProvider =
    StateNotifierProvider<ThemeController, ThemeSettings>((ref) {
  final controller = ThemeController();
  controller.restore();
  return controller;
});

final aiServiceProvider = Provider<AiService>((ref) {
  final service = AiService();
  service.restore();
  return service;
});

final aiTuningServiceProvider = Provider<AiTuningService>((ref) {
  return AiTuningService(ref.read(aiServiceProvider));
});

final moodDjServiceProvider = Provider<MoodDjService>((ref) {
  return MoodDjService(
    ref.read(aiServiceProvider),
    ref.read(primarySourceProvider),
  );
});
