# 拾音 · Shiyin

开源的 B 站音乐播放器（Android 优先，后续 Windows）。把 B 站当成音乐库来听：音乐区发现、搜索、收藏夹同步、离线下载、歌词。

> 拾音是非官方客户端，与哔哩哔哩（bilibili）无任何关联。应用只使用公开接口，不提供破解、去 DRM、绕过付费/大会员等功能。下载仅用于个人离线缓存，请勿传播。

## 功能（v0.2）

- 扫码登录（Cookie 仅保存在本机安全存储）
- 首页发现：B 站音乐区排行与分区
- 搜索视频并按「歌名 - 歌手」拆分曲目
- 播放：DASH 音频流、队列/随机/循环、后台播放 + 通知栏/锁屏控制（audio_service）
- 多 P 视频播放时自动展开为分 P 曲目
- 收藏夹同步：收藏夹列表、分P 拆曲
- 离线下载：下载队列、断点续传、我的下载离线播放
- 歌词：B 站字幕（含 AI 字幕）优先，缺失时回退到 LRCLIB；逐行高亮与自动滚动
- 图标：Q 版伊蕾娜抱网易云图标（`assets/icon`）
- UI：Android 17 / Neural Expressive 风格（毛玻璃、渐变光晕粒子背景、悬浮胶囊导航、迷你播放器）
- Pad 适配：宽屏自动切侧边导航栏 + 播放页左右分栏
- 音质：大会员 Hi-Res / 无损优先（FLAC），支持自动 / Hi-Res / 标准切换，下载同步保存 FLAC

## 扩展设计

- `lib/core/source/source_api.dart`：`MusicSource` / `StreamInfo` / `HomeSection`
- `lib/core/source/source_registry.dart`：音源注册表
- `lib/lyrics/`：`LyricsProvider` 多源歌词链
- `lib/source/bilibili/`：B 站音源实现（WBI 签名、扫码登录、playurl、收藏夹）

后续要加本地音源、WebDAV 或其它平台，只需新增一个 `source-xxx` 实现并注册到 Registry。

## 构建

本地需要 Flutter SDK。本仓库的 Android 平台文件由 CI 生成：

```bash
python3 scripts/patch_android.py   # 在 CI 生成的 android/ 目录上执行
flutter pub get
flutter build apk --release --split-per-abi
```

推送到 `main` 或手动触发 GitHub Actions `Android` workflow 会自动构建 APK 并上传 artifact。

## 致谢与许可

- 协议：[GPL-3.0](LICENSE)
- B 站 API 参考：[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
- WBI 签名 / 登录 / 播放流解析思路参考 [AprDeci/bili-music](https://github.com/AprDeci/bili-music)（MIT License, Copyright (c) 2026 AprDec）
- 部分实现思路参考 [NaivG/bilimusic](https://github.com/NaivG/bilimusic)（AGPL-3.0，仅参考未复制代码）
