# SoundPick 拾音

把 B 站当成你的音乐库来听。

SoundPick 拾音是一个开源的 B 站音乐播放器，支持 Android 和 Windows。不用再翻视频找歌，打开它就能发现音乐区的好歌、听收藏夹、离线缓存、跟唱滚动歌词，还能让 AI 帮你调音和挑歌单。

> 拾音是非官方客户端，与哔哩哔哩无任何关联。应用只使用公开接口，不提供破解、去 DRM、绕过付费/大会员等功能。下载仅用于个人离线缓存，请勿传播。

## 能做什么

**发现与搜索**
- 首页刷 B 站音乐区热门、原创、翻唱、演奏
- 搜歌名、歌手或 UP 主，自动把「歌名 - 歌手」拆好
- 结果、收藏夹、最近播放里长按任意歌曲，可以「下一首播放」「添加到播放列表」「添加到 B 站收藏夹」或直接下载

**听歌**
- 扫码登录 B 站账号
- 收藏夹一键播放整个夹子；多 P 视频自动拆成分 P 曲目
- 播放队列随便看、随便删；随机 / 循环 / 单曲循环、倍速、睡眠定时
- 锁屏通知和耳机控制，退到后台也能接着放
- 歌词跟着走：优先 B 站字幕（含 AI 字幕），没有就自动找 LRCLIB

**歌单**
- 自己建本地歌单，随手把歌加进去，也能重命名、删除
- 收藏夹、本地歌单、下载列表都能一键从头播

**下载（只下音频）**
- 下载前可以选音质：Hi-Res / 无损 FLAC、192K、132K、64K……
- 只拉音频流，不下载视频轨，流量省很多
- 断点续传、暂停继续
- 下载完自动「净化」文件名：提取「歌名 - 歌手」重命名；标题里没写歌手就只留歌名，不瞎猜
- 不满意可以自己改名，也可以手动触发规则净化或 AI 净化

**AI（免费，每天 100 点）**
- **AI 调音大师**：根据每首歌的风格，生成一套 10 段均衡器 + 声场参数，听感直接变
- **情绪音乐师**：说一下现在的心情，AI 从 B 站音乐里挑 8~12 首排成歌单
- **AI 净化**：让 AI 整理下载文件的歌名歌手（同样严格，不编造歌手）

首次用 AI 功能前会请你读完使用要求再同意，之后每天有 100 点免费额度；设置页和 AI 页面都能看到今天剩多少点。

**账号与界面**
- 「我的」和设置页显示 B 站头像、昵称、UID、等级、大会员状态
- Material You 壁纸取色，跟随主题流动的背景，圆润的胶囊导航
- 手机上底部导航，平板/电脑自动变侧边栏；Windows 窗口可自由调整大小

**自动更新**
- 启动时自动检查新版本（可在设置里关掉），有新版会提示下载
- Android 直接下载安装 APK；Windows 下载更新包，解压覆盖旧版即可

## 下载

到 [Releases](https://github.com/Sky2013cc/shiyin/releases) 下载最新版本：

- **Android**：选 `app-arm64-v8a-release.apk`（绝大多数手机装这个），老机型选 `armv7a`
- **Windows**：下载 `shiyin-windows-x64.zip`，解压后运行 `shiyin.exe`

支持 Android 8.0+、Windows 10/11 x64。

## 支持一下

觉得好用就给个 Star，遇到问题或有想要的功能可以提 Issue。

## 致谢与许可

- [media_kit](https://github.com/media-kit/media-kit)（mpv）— 播放内核
- [audio_service](https://github.com/ryanheise/audio_service) — 后台播放与通知栏控制
- B 站 API 参考：[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)、[AprDeci/bili-music](https://github.com/AprDeci/bili-music)（WBI 签名思路参考，MIT）
- 歌词缺失时回退到 [LRCLIB](https://lrclib.net)

代码以 [GPL-3.0](LICENSE) 开源，欢迎一起玩。
