# yt-dlp → Swift 概念映射 / yt-dlp → Swift Concept Mapping

yt-dlp 版本参考：**2026.11.23**（`https://github.com/yt-dlp/yt-dlp`，Unlicense）。
本插件**不是** yt-dlp 的移植版本，也不包含 yt-dlp 源码（Python，无法在 iOS
运行）；它是用 Swift 重新实现的 yt-dlp 核心概念子集。下表说明每一项的
对应关系、移植程度与诚实边界。

Reference yt-dlp version: **2026.11.23**. This plugin is **not** a port of
yt-dlp and contains no yt-dlp source (Python cannot run on iOS). It
re-implements a subset of yt-dlp's core concepts in Swift. The table below
states what is ported, where it lives, and what is deliberately not ported.

## 已移植 / Ported

| yt-dlp 概念 | yt-dlp 位置 | 本插件实现 |
|---|---|---|
| 提取器注册表：按 URL 选提取器，`GenericIE` 兜底 | `yt_dlp/YoutubeDL.py` `get_info_extractor()`；`yt_dlp/extractor/__init__.py` `gen_extractors()` | `Sources/YTDLPCore/ExtractorRegistry.swift` — `ExtractorRegistry.extract(urlString:)`，YouTube 优先、Generic 兜底 |
| 提取器协议：`suitable()` + `_real_extract()` | `yt_dlp/extractor/common.py` `InfoExtractor` | `VideoExtractor` 协议（`canHandle(url:)` + `extract(url:)`），同文件 |
| YouTube 提取：Innertube `player` 接口取 `streamingData` + `videoDetails` | `yt_dlp/extractor/youtube.py` `YoutubeIE` | `Sources/YTDLPCore/YouTubeExtractor.swift` — WEB 客户端 POST `youtubei/v1/player`，解析 `formats` / `adaptiveFormats` / `videoDetails`，oEmbed 兜底标题 |
| 视频 ID 提取（watch / youtu.be / shorts / embed / live） | `YoutubeIE._match_id()` | `YouTubeExtractor.videoID(from:)` |
| 通用提取：`<video>` / `<source>`、Open Graph、Twitter Player、JSON-LD `VideoObject` | `yt_dlp/extractor/generic.py` `GenericIE` | `Sources/YTDLPCore/GenericExtractor.swift` — `parseHTML(_:baseURL:)`；直链媒体 URL 视为单格式视频 |
| 格式选择 `-f best` / `bestvideo+bestaudio` / `bestaudio` | `yt_dlp/YoutubeDL.py` `process_video_result()` + `yt_dlp/utils/_utils.py` `FormatSorter` | `Sources/YTDLPCore/FormatSelector.swift` — 按高度 → 帧率 → 码率 → 容器（mp4 > webm）排序；仅实现 `FormatSorter` 的主导项 |
| 文件名模板 `%(title)s-%(id)s.%(ext)s` + `sanitize_filename` | `yt_dlp/YoutubeDL.py` `prepare_filename()`；`yt_dlp/utils/_utils.py` `sanitize_filename()` | `Sources/YTDLPCore/FilenameSanitizer.swift` |
| 直接下载（HTTP downloader）+ 进度回调 | `yt_dlp/downloader/http.py` `HttpFD` | `Sources/YTDLPCore/DownloadService.swift` — `URLSessionDownloadDelegate`，进度回调，已存在文件跳过（yt-dlp 式） |
| 信息字典（`id/title/uploader/duration/thumbnail/formats`） | 各提取器返回的 info dict | `Sources/YTDLPCore/Models.swift` — `VideoInfo` / `MediaFormat` |

## 未移植 / Deliberately NOT ported

| yt-dlp 能力 | 状态 | 原因 / 替代 |
|---|---|---|
| 1000+ 站点提取器 | 未移植（仅 YouTube + Generic） | 工作量与维护面超出插件范围；未知站点走 Generic 提取，失败时报 `noFormats`，不伪造结果 |
| 签名解密（`signatureCipher` / `n` 参数，player JS） | 未移植 | 需要 JS 引擎 / 持续跟进 `base.js`；被加密的格式计入 `VideoInfo.cipheredFormatCount`，UI 明确提示，全部被加密时报 `cipheredOnly` |
| 登录 / Cookie / PO token / 年龄限制绕过 | 未移植 | 需要用户凭证与持续对抗；需登录的视频按 Innertube `playabilityStatus` 原样报错 |
| 字幕、章节、缩略图下载、元数据写入 | 未移植 | 超出 0.1.0 范围；可后续按需加 |
| ffmpeg 后处理：音视频合并、转码、重封装 | 未移植 | iOS 无 ffmpeg；下载的是原样文件。`bestvideo+bestaudio` 会下载两个独立文件，不合并（UI 与 README 已说明） |
| 播放列表、频道、搜索 | 未移植 | 仅支持单个视频链接 |
| 断点续传 | 未移植 | `DownloadService` 每次完整下载；可后续加 `Range` 支持 |
| 代理、限速、重试策略 | 未移植 | 使用系统默认 `URLSession` 行为 |

## 需要跟随上游更新的常量 / Constants to bump from upstream

| 常量 | 位置 | 说明 |
|---|---|---|
| Innertube WEB 客户端版本 | `YouTubeExtractor.innertubeClientVersion`（当前 `2.20250101.00.00`） | YouTube 会软禁过期的 WEB 客户端版本；失效时先从 `yt_dlp/extractor/youtube/_base.py` 抄最新版本 |
| Innertube WEB API Key | `YouTubeExtractor.innertubeAPIKey` | YouTube 网页自带的公开 Key，仅授权 player 调用，不是用户凭证；上游更换时同步更新 |
