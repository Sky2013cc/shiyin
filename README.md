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
- 只下载音频：下载只取 DASH 音频流（不含视频轨），下载前可选音质（Hi-Res/FLAC、192K、132K、64K 等）
- 文件名净化：下载后自动提取「歌名 - 歌手」并重命名（只认标题里明确写出的歌手，识别不到就留空）；支持设置里开关、下载页单曲 AI 净化 / AI 净化全部、规则净化与手动重命名
- 播放列表 / 本地歌单：本地歌单新建/重命名/删除、歌曲长按或「更多」里添加到播放列表；「下一首播放」；播放页可打开播放队列（查看/移除/清空）
- 收藏夹增强：收藏夹列表「一键播放」整夹歌曲；任意歌曲可「添加到 B 站收藏夹」
- B 站账号资料：我的 / 设置页显示头像、昵称、UID、等级与大会员状态（月度/年度/未开通）
- 后台保活：audio_service 前台服务在暂停时也保持存活，锁屏/后台继续播放
- 自动更新：启动时检查 GitHub Release（可在设置关闭），设置页手动检查并下载安装 APK
- 歌词：B 站字幕（含 AI 字幕）优先，缺失时回退到 LRCLIB；逐行高亮与自动滚动
- AI 调音大师：把当前歌曲交给 notrack-c 大模型，生成调音关键词、听感描述与 10 段均衡器/声场参数，实时生效（仅对当前歌曲生效）
- 情绪音乐师：选择一个心情或补充一句话，AI 从 B 站音乐搜索结果里挑选 8~12 首并生成歌单，可一键播放
- AI 服务使用门槛：首次使用任何 AI 功能前必须滑动阅读全部使用要求并同意，随后向服务器注册本机专用密钥，密钥保存在系统安全存储中；使用要求禁止反代、违法使用、滥用等（详见 设置 → AI 服务）
- AI 点数限额：每个密钥每天 100 点；输入 20 点/百万 token、输出 80 点/百万 token、缓存输入 2 点/百万 token（UTC+8 零点重置）；设置页与 AI 页面会显示今日剩余点数
- 图标：Q 版伊蕾娜抱网易云图标（`assets/icon`）
- UI：Android 17 / Material 3 Expressive 原生风格（Material You 动态取色、纯色 tonal 表面、InkSparkle 水波纹、页面转场动画、可拖动底部胶囊导航、随主题流动的动态背景、触控反馈）
- Pad 适配：宽屏自动切侧边导航栏 + 播放页左右分栏
- 音质：大会员 Hi-Res / 无损优先（FLAC），支持自动 / Hi-Res / 标准切换，下载同步保存 FLAC

## 扩展设计

- `lib/core/source/source_api.dart`：`MusicSource` / `StreamInfo` / `HomeSection`
- `lib/core/source/source_registry.dart`：音源注册表
- `lib/lyrics/`：`LyricsProvider` 多源歌词链
- `lib/source/bilibili/`：B 站音源实现（WBI 签名、扫码登录、playurl、收藏夹）

后续要加本地音源、WebDAV 或其它平台，只需新增一个 `source-xxx` 实现并注册到 Registry。

## AI 服务（notrack-c）

- 入口：播放页「AI调音」、音效页「AI 调音大师」、发现页「情绪音乐师」、设置页「AI 服务」。
- 统一网关 `lib/ai/ai_service.dart`：所有 AI 功能都必须经过 `ensureAiReady()`（`lib/features/ai/ai_gate.dart`）。
  1. 拉取服务器使用要求：`GET https://notrack.yuzucloud.xyz/v1/ai/usage-terms`
  2. 首次（或条款版本更新时）展示全文，必须滑动到底部才能勾选同意
  3. 同意后调用 `POST /v1/ai/keys/register` 注册本机专用密钥
  4. 密钥存入 `flutter_secure_storage`，条款版本存本地；之后的对话请求带 `Authorization: Bearer <key>` 调用 `/v1/chat/completions`（模型 `notrack-c`）
- 使用要求核心：禁止反代/二次转发/搭建公共镜像；禁止违法与侵权内容；禁止批量注册、绕过限流、攻击滥用；禁止转售/公开密钥或商用；请勿输入敏感个人信息。全文以服务器返回为准。
- 以后新增任何 AI 能力都必须复用这套「先阅读条款、再注册密钥、本地安全存储」的流程，不得绕开网关直接发请求。
- 每日额度：`GET /v1/ai/quota`（Bearer key）返回今日已用/剩余点数，超限时对话接口返回 429 `daily_quota_exceeded`。

## 构建

本地需要 Flutter SDK。本仓库的 Android 平台文件由 CI 生成：

```bash
python3 scripts/patch_android.py   # 在 CI 生成的 android/ 目录上执行
flutter pub get
flutter build apk --release --split-per-abi
```

推送到 `main` 或手动触发 GitHub Actions `Android` workflow 会自动构建 APK 并上传 artifact。
打 `v*` 标签（如 `v0.5.0`）时，workflow 会把构建出的 APK 自动发布到 GitHub Release。

## 致谢与许可

- 协议：[GPL-3.0](LICENSE)
- B 站 API 参考：[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
- WBI 签名 / 登录 / 播放流解析思路参考 [AprDeci/bili-music](https://github.com/AprDeci/bili-music)（MIT License, Copyright (c) 2026 AprDec）
- 部分实现思路参考 [NaivG/bilimusic](https://github.com/NaivG/bilimusic)（AGPL-3.0，仅参考未复制代码）
