import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/providers.dart';
import '../../source/bilibili/bili_user.dart';
import '../../ui/ambient_background.dart';
import '../../ui/glass.dart';
import '../ai/ai_quota_chip.dart';
import '../ai/ai_terms_page.dart';
import '../auth/login_page.dart';
import '../effects/effects_page.dart';
import 'playback_settings_page.dart';
import 'update_flow.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const _seeds = <int>[
    0xFF4F6BFF,
    0xFF6C5CE7,
    0xFFFF5C8A,
    0xFF43D6A0,
    0xFFFFB84D,
    0xFF4FD1FF,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final themeSettings = ref.watch(themeControllerProvider);
    final quality = ref.watch(settingsControllerProvider);
    final themeCtrl = ref.read(themeControllerProvider.notifier);
    final settingsCtrl = ref.read(settingsControllerProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBackground()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: Row(
                    children: [
                      Glass(
                        width: 44,
                        height: 44,
                        borderRadius: 22,
                        onTap: () => Navigator.of(context).pop(),
                        child: const Icon(Icons.arrow_back_rounded),
                      ),
                      Expanded(
                        child: Center(
                          child: Text('设置', style: Theme.of(context).textTheme.titleLarge),
                        ),
                      ),
                      const SizedBox(width: 44),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                    children: [
                      _sectionTitle(context, '外观'),
                      Glass(
                        borderRadius: 26,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('主题模式', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                _chip('跟随系统', themeSettings.mode == ThemeMode.system, scheme,
                                    () => themeCtrl.setMode(ThemeMode.system)),
                                _chip('浅色', themeSettings.mode == ThemeMode.light, scheme,
                                    () => themeCtrl.setMode(ThemeMode.light)),
                                _chip('深色', themeSettings.mode == ThemeMode.dark, scheme,
                                    () => themeCtrl.setMode(ThemeMode.dark)),
                              ],
                            ),
                            const SizedBox(height: 18),
                            const Text('主题色', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              children: [
                                GestureDetector(
                                  onTap: () => themeCtrl.setDynamicColor(true),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: SweepGradient(colors: [
                                        scheme.primary,
                                        scheme.tertiary,
                                        scheme.secondary,
                                        scheme.primary,
                                      ]),
                                      border: Border.all(
                                        color: themeSettings.dynamicColor
                                            ? scheme.onSurface
                                            : Colors.transparent,
                                        width: 3,
                                      ),
                                    ),
                                    child: themeSettings.dynamicColor
                                        ? Icon(Icons.check_rounded,
                                            color: scheme.onPrimary, size: 20)
                                        : null,
                                  ),
                                ),
                                for (final seed in _seeds)
                                  GestureDetector(
                                    onTap: () => themeCtrl.setSeed(seed),
                                    child: Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Color(seed),
                                        border: Border.all(
                                          color: !themeSettings.dynamicColor &&
                                                  themeSettings.seedValue == seed
                                              ? scheme.onSurface
                                              : Colors.transparent,
                                          width: 3,
                                        ),
                                      ),
                                      child: !themeSettings.dynamicColor &&
                                              themeSettings.seedValue == seed
                                          ? const Icon(Icons.check_rounded,
                                              color: Colors.white, size: 20)
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              themeSettings.dynamicColor
                                  ? '已跟随系统壁纸取色（Material You）；点击色块可改用固定主题色'
                                  : '正在使用固定主题色；点击最左侧色环可跟随系统壁纸',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      _sectionTitle(context, '播放'),
                      Glass(
                        borderRadius: 26,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('默认音质', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              'Hi-Res 需要登录大会员账号，没有无损源时自动退回最高码率',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                _chip('自动', quality == 'auto', scheme,
                                    () => settingsCtrl.setQuality('auto')),
                                _chip('Hi-Res 优先', quality == 'hires', scheme,
                                    () => settingsCtrl.setQuality('hires')),
                                _chip('标准', quality == 'standard', scheme,
                                    () => settingsCtrl.setQuality('standard')),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.all(14),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const EffectsPage()),
                          );
                        },
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: scheme.primaryContainer,
                              ),
                              child: Icon(Icons.tune_rounded, color: scheme.onPrimaryContainer),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('音效与均衡器', style: TextStyle(fontWeight: FontWeight.w800)),
                                  SizedBox(height: 2),
                                  Text('预设音效 / 10 段自定义均衡器', style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Glass(
                        borderRadius: 24,
                        padding: const EdgeInsets.all(14),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => const PlaybackSettingsPage()),
                          );
                        },
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: scheme.primaryContainer,
                              ),
                              child: Icon(Icons.devices_rounded, color: scheme.onPrimaryContainer),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('播放与设备', style: TextStyle(fontWeight: FontWeight.w800)),
                                  SizedBox(height: 2),
                                  Text('外部设备 / 常亮 / 音量均衡 / 边听边存 / 存储空间 / 网易云导入',
                                      style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      _sectionTitle(context, '下载'),
                      Glass(
                        borderRadius: 26,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('仅下载音频（不下载视频轨）',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              '下载时选择音质，只拉取 DASH 音频流，比下载视频省很多流量',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Consumer(
                              builder: (context, ref, _) {
                                final autoPurify = ref.watch(autoPurifyPrefProvider);
                                return SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('下载后自动净化文件名',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                  subtitle: Text(
                                    '自动提取「歌名 - 歌手」并重命名；识别不到歌手就只保留歌名',
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                  value: autoPurify,
                                  onChanged: (v) => ref
                                      .read(autoPurifyPrefProvider.notifier)
                                      .set(v),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      _sectionTitle(context, 'B 站账号'),
                      const _BiliAccountCard(),
                      const SizedBox(height: 18),
                      _sectionTitle(context, 'AI 服务'),
                      const _AiServiceCard(),
                      const SizedBox(height: 18),
                      _sectionTitle(context, '关于与更新'),
                      const UpdateCard(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    );
  }

  Widget _chip(String label, bool selected, ColorScheme scheme, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? scheme.onPrimary : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _AiServiceCard extends ConsumerStatefulWidget {
  const _AiServiceCard();

  @override
  ConsumerState<_AiServiceCard> createState() => _AiServiceCardState();
}

class _AiServiceCardState extends ConsumerState<_AiServiceCard> {
  bool _loaded = false;
  bool _hasKey = false;
  String _masked = '未注册';
  String? _version;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final ai = ref.read(aiServiceProvider);
    await ai.restore();
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _hasKey = ai.hasKey;
      _masked = ai.maskedKey;
      _version = ai.termsVersion;
    });
  }

  Future<void> _open() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AiTermsPage(forceRead: true),
      ),
    );
    await _refresh();
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        title: const Text('清除本地 AI 密钥？'),
        content: const Text('清除后需要重新阅读使用要求并注册，才能继续使用 AI 功能。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(aiServiceProvider).clearLocalRegistration();
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清除本地 AI 密钥')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = !_loaded
        ? '读取中…'
        : _hasKey
            ? '已注册 · 密钥 $_masked${_version == null || _version!.isEmpty ? '' : ' · 条款 $_version'}'
            : '未注册 · 使用前需阅读并同意使用要求';
    return Glass(
      borderRadius: 26,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: scheme.secondaryContainer,
                ),
                child: Icon(Icons.memory_rounded, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('notrack-c AI 服务',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(status,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            )),
                  ],
                ),
              ),
              if (_loaded && _hasKey)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('已注册',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      )),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'AI 调音大师、情绪音乐师共用这一个本地密钥，保存在设备安全存储中。'
            '使用本服务前必须阅读并同意使用要求（禁止反代、禁止违法使用、禁止滥用等）。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.5,
                ),
          ),
          const SizedBox(height: 10),
          if (_hasKey) ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: AiQuotaChip(),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              OutlinedButton(
                onPressed: _open,
                style: OutlinedButton.styleFrom(
                  shape: const StadiumBorder(),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: Text(_hasKey ? '查看使用要求' : '阅读并注册'),
              ),
              if (_hasKey) ...[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _clear,
                  child: const Text('清除本地密钥'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _BiliAccountCard extends ConsumerWidget {
  const _BiliAccountCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final session = ref.watch(sessionControllerProvider);
    if (!session.isLoggedIn) {
      return Glass(
        borderRadius: 26,
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primaryContainer,
              ),
              child: Icon(Icons.person_outline_rounded, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('未登录 B 站账号',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const LoginPage()),
                );
              },
              child: const Text('扫码登录'),
            ),
          ],
        ),
      );
    }
    final infoAsync = ref.watch(biliUserInfoProvider);
    final info = infoAsync.valueOrNull;
    final name = (info?.name.isNotEmpty ?? false) ? info!.name : '已登录';
    final face = info?.face ?? '';
    return Glass(
      borderRadius: 26,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primaryContainer,
            ),
            clipBehavior: Clip.antiAlias,
            child: face.isEmpty
                ? Icon(Icons.person_rounded, size: 30, color: scheme.onPrimaryContainer)
                : Image.network(
                    face,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(Icons.person_rounded,
                        size: 30, color: scheme.onPrimaryContainer),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    if (info != null) ...[
                      const SizedBox(width: 6),
                      _SettingsVipBadge(info: info),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  info == null
                      ? 'UID ${session.dedeUserId}${infoAsync.isLoading ? ' · 加载资料中…' : ''}'
                      : 'UID ${info.mid == 0 ? session.dedeUserId : info.mid} · Lv${info.level}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '刷新资料',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(biliUserInfoProvider),
          ),
          TextButton(
            onPressed: () async {
              final notifier =
                  ref.read(sessionControllerProvider.notifier);
              final ok = await notifier.logout();
              if (!ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      notifier.lastPersistenceError ??
                          '退出登录失败：本地凭据未清除，重启后可能恢复登录',
                    ),
                  ),
                );
              }
            },
            child: const Text('退出'),
          ),
        ],
      ),
    );
  }
}

class _SettingsVipBadge extends StatelessWidget {
  const _SettingsVipBadge({required this.info});

  final BiliUserInfo info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final vip = info.isVip;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: vip ? const Color(0xFFFFE9C2) : scheme.surfaceContainerHighest,
        border: Border.all(
          color: vip ? const Color(0xFFE0A552) : scheme.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            vip ? Icons.workspace_premium_rounded : Icons.cancel_outlined,
            size: 13,
            color: vip ? const Color(0xFF8A5A12) : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
          Text(
            info.vipLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: vip ? const Color(0xFF8A5A12) : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
