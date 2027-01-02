# Gnoix_Plugin — YT-DLP 插件

> Gnoix 插件：把 yt-dlp 的核心概念用 Swift 原生实现，解析 YouTube 与通用
> 网页视频链接，下载最佳画质。
>
> A Gnoix plugin that re-implements yt-dlp's core concepts natively in Swift:
> resolve YouTube and generic web video links and download the best quality.

**状态 / Status：0.1.0，未在真机验证。** iOS 编译与 iPhone 真机验证尚未完成
（本仓库是在无 Xcode 的 Linux 环境上搭建的，见「验证状态」）。

---

## 插件源 / Plugin source

本仓库同时是 iSkyJIE 的 Gnoix 插件源，收录 **Aloha**、**魔力（MagicDD）**
的正式版、RayofMoss 的安卓容器与 JIT 工具正式版，以及 Gnoix 官方源、Alxa Store 源与牛哥插件源的全部插件。在 Gnoix 插件源里订阅下面的地址
即可安装与更新：

```
https://raw.githubusercontent.com/iSkyJIE/Gnoix_Plugin/main/index.json
```

索引格式与官方源一致；`scripts/sync-plugin-source.py` 每天自动跟随两个
插件仓库的 Latest 正式版（校验 SHA-256 与包内 manifest）并合并官方源
、Alxa Store 源与牛哥插件源全部插件更新索引，测试版不进源。

---

## 目录 / Contents

- [它是什么 / What it is](#它是什么--what-it-is)
- [诚实说明：它不是 yt-dlp / Honest limits](#诚实说明它不是-yt-dlp--honest-limits)
- [安装 / Install](#安装--install)
- [构建 / Build](#构建--build)
- [语言跟随系统 / Language follows system](#语言跟随系统--language-follows-system)
- [宿主契约 / Host contract](#宿主契约--host-contract)
- [仓库结构 / Layout](#仓库结构--layout)
- [验证状态 / Verification status](#验证状态--verification-status)
- [许可 / License](#许可--license)

---

## 它是什么 / What it is

Gnoix（https://github.com/iSkyJIE/Gnoix）的一个外部插件模块。粘贴视频链接，
插件解析出可用格式，播放走宿主的网页播放器，下载保存到模块数据目录。

- 提取器：YouTube（Innertube `player` 接口）+ 通用网页（`<video>` / Open Graph /
  Twitter Player / JSON-LD `VideoObject`）+ 直链媒体 URL。
- 格式选择：对应 yt-dlp `-f best` / `bestvideo+bestaudio` / `bestaudio`
  （设置页可改，默认 `bestvideo+bestaudio`，即 yt-dlp 默认行为）。
- 文件名：`%(title)s-%(id)s.%(ext)s`，非法字符替换（见
  `Sources/YTDLPCore/FilenameSanitizer.swift`）。
- 历史记录：最近 20 条，存在宿主偏好设置里。

概念映射与移植边界见 [docs/YTDLP-MAPPING.md](docs/YTDLP-MAPPING.md)。

## 诚实说明：它不是 yt-dlp / Honest limits

**yt-dlp 是 Python 程序（Unlicense，参考版本 2026.11.23），无法在 iOS 上运行。**
Gnoix 宿主内没有 Python 运行时，内嵌 CPython 不在 0.1.0 的范围。
所以本仓库**不包含 yt-dlp 源码，也不是完整移植**。不要把它当成 yt-dlp。

具体做不到的事（代码里是明确报错，不是静默失败）：

- **只有 2 个提取器**（YouTube、Generic），不是 yt-dlp 的 1000+ 个。
- **不支持签名解密**：YouTube 上 `signatureCipher` 加密的格式不可用，会计入
  `cipheredFormatCount` 并在界面提示；全部被加密时明确报错。
- **不支持登录 / Cookie / PO token / 年龄限制绕过**；需登录的视频按
  YouTube 返回的 `playabilityStatus` 原样报错。
- **不合并音视频、不转码**：没有 ffmpeg。`bestvideo+bestaudio` 会下载两个
  独立文件；`best` 优先选已合并的单文件。
- **不支持播放列表、频道、搜索、字幕、断点续传**。

## 安装 / Install

1. 用下面的构建步骤产出 `YTDLPPlugin-<版本>.gnoixplugin.zip`，解压得到
   `YTDLPPlugin.gnoixplugin` 目录。
2. 把该目录放进 Gnoix 的插件目录：**文件 App → Gnoix → Plugins**
   （或用宿主的插件导入功能导入 zip）。
3. **重启 Gnoix**。宿主启动时扫描 `Documents/Plugins`，用宿主证书递归重签
   后 `dlopen` 加载；入口类注册成功后模块出现在 Tab 栏。
4. 插件管理页可单独启用 / 禁用本插件（改动需重启生效）。

插件清单 `manifest.json`：id `com.gnoix.plugin.ytdlp`，apiVersion `1`，
入口类 `YTDLPPluginEntry`，版本 `0.1.0`。更新地址指向本仓库的
GitHub Releases（`https://api.github.com/repos/iSkyJIE/Gnoix_Plugin/releases/latest`），
宿主的 `PluginUpdateService` 支持该格式。

## 构建 / Build

### 只验证核心（Linux / macOS，无需 Xcode）

纯 Swift 核心 `YTDLPCore` 不依赖宿主、不依赖 SwiftUI，可直接跑测试：

```bash
./scripts/build-core-linux.sh   # swift build + swift test
```

### 完整插件（需要 macOS + Xcode + Gnoix 仓库）

插件目标链接宿主提供的 `GnoixPluginKit`，**不自带宿主代码**：

```bash
# 1. 检出宿主，编译出 GnoixPluginKit.framework（宿主工程里是 target，没有独立 scheme）
git clone https://github.com/iSkyJIE/Gnoix ~/workspace/Gnoix
xcodebuild -project ~/workspace/Gnoix/Gnoix.xcodeproj -target GnoixPluginKit \
  -configuration Release -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO build

# 2. 把 GNOIX_PATH 指向包含 GnoixPluginKit.framework 的目录，打包插件
GNOIX_PATH=<含 GnoixPluginKit.framework 的目录> ./scripts/package-plugin.sh
# 产物：build/YTDLPPlugin.gnoixplugin/ 与 build/YTDLPPlugin-0.1.0.gnoixplugin.zip
```

构建产物**不签名**（`CODE_SIGNING_ALLOWED=NO`）；宿主加载外部插件时
会用宿主证书重签，这是宿主 `ModulePluginLoader` 的既有行为。

也可以用 GitHub Actions：`.github/workflows/build.yml` 在 macOS runner 上
检出 Gnoix、编译 PluginKit、打包插件并上传 artifact（保留 14 天）；
Linux job 只跑 `YTDLPCore` 测试。

> 注意：插件须与宿主用相同或兼容的 Swift 工具链编译（Swift 无稳定 ABI）。
> 若宿主升级 Xcode / Swift 版本后加载失败，先用同版本工具链重新打包。

## 语言跟随系统 / Language follows system

界面语言默认**跟随系统 / 宿主设置**，不写死中文：

- 宿主 `LanguageManager`（`AppLanguage`：system / zh-Hans / en，默认 system）
  是语言的唯一来源；插件用公开的 `LanguageManager.isCurrentlyEnglish()`
  判断当前语言，并监听 `.languageDidChange`
  （`GnoixLanguageDidChangeNotification`）即时刷新界面，无需重启。
- 文案在插件 framework 自带的 `Resources/zh-Hans.lproj/Localizable.strings`
  与 `Resources/en.lproj/Localizable.strings`，中文为基础语言。
  宿主只改写 `Bundle.main` 的语言，插件因此**显式读自己的 bundle**，
  不依赖 `Bundle.main.localizedString`。
- 所有界面字符串都走 `L.string(_:)`；中英文缺失时会回退到另一语言，
  再回退到 key 本身，界面不会出现空标签。

实现见 `Sources/YTDLPPlugin/Localization.swift`。

## 宿主契约 / Host contract

按 Gnoix 宿主源码核实（`Gnoix/PluginHost/ModulePluginLoader.swift`、
`PluginKit/Contract/*`、`PluginKit/Plugin/*`，2026-12-03 核对）：

| 契约项 | 本插件 |
|---|---|
| 契约版本 `ModulePluginLoader.apiVersion` | `1`（manifest `apiVersion: 1`，Info.plist `GnoixPluginAPIVersion: 1`） |
| 插件形态 | 目录 `.gnoixplugin`：`manifest.json` + `YTDLPPlugin.framework/YTDLPPlugin` |
| 入口 | `@objc(YTDLPPluginEntry)`，实现 `GnoixPluginEntryPoint`，`register()` 调 `ModuleRegistry.shared.register(...)` |
| 模块 id | `com.gnoix.plugin.ytdlp`（须与 manifest id 一致，加载器按此校验） |
| 模块协议 | `GnoixModule`：descriptor（order 10，图标 `arrow.down.circle`）、能力 `largeCache` |
| 服务来源 | 只用注入的 `GnoixModuleContext`（preferences / theme / storage / network / logger），不用宿主单例，不 import 其他模块 |
| 播放 | `GnoixPlayerSurfaceRegistry.makeWebPlayer(url:)`（宿主提供的网页播放器） |
| iOS 要求 | iOS 16+ |

## 仓库结构 / Layout

```
Gnoix_Plugin/
├── manifest.json                  # 插件清单（id / apiVersion / entryClass / updateURL）
├── GnoixPlugin-Info.plist       # framework 内嵌清单模板（GnoixPlugin* 键）
├── Package.swift                  # 仅 YTDLPCore + 测试（Linux/macOS 可跑）
├── YTDLPPlugin.xcodeproj/        # 完整插件 framework 工程（需 Xcode + GnoixPluginKit）
├── Sources/
│   ├── YTDLPCore/                 # 纯 Swift 核心，零宿主依赖
│   │   ├── Models.swift           # VideoInfo / MediaFormat / ExtractorError
│   │   ├── ExtractorRegistry.swift# 提取器注册表（YouTube 优先，Generic 兜底）
│   │   ├── YouTubeExtractor.swift # Innertube player API 解析
│   │   ├── GenericExtractor.swift # 通用网页解析
│   │   ├── FormatSelector.swift   # -f best / bestvideo+bestaudio / bestaudio
│   │   ├── FilenameSanitizer.swift# %(title)s-%(id)s.%(ext)s
│   │   └── DownloadService.swift  # URLSession 直接下载 + 进度
│   └── YTDLPPlugin/               # 宿主插件层（import GnoixPluginKit）
│       ├── YTDLPPluginEntry.swift # @objc 入口类
│       ├── YTDLPModule.swift      # GnoixModule 实现
│       ├── YTDLPHomeView.swift    # 解析 / 格式列表 / 播放 / 下载 / 历史
│       ├── YTDLPSettingsView.swift# 格式偏好 / 画质上限 / 清理缓存 / 关于
│       └── Localization.swift     # 跟随系统语言
├── Resources/
│   ├── zh-Hans.lproj/Localizable.strings
│   └── en.lproj/Localizable.strings
├── Tests/
│   └── YTDLPCoreTests/            # XCTest（无网络）+ Fixtures/
├── scripts/
│   ├── build-core-linux.sh        # swift build + swift test
│   └── package-plugin.sh          # xcodebuild 打包 .gnoixplugin
├── .github/workflows/build.yml    # macOS 打包 + Linux 核心测试
└── docs/
    └── YTDLP-MAPPING.md           # yt-dlp 概念映射表（已移植 / 未移植）
```

## 验证状态 / Verification status

- [x] 宿主契约已按 Gnoix 源码核实（2026-12-03）：apiVersion、manifest 字段、
  入口协议、模块协议、context 字段、播放器注册表、语言管理器。
  另核实：宿主工程有 `GnoixPluginKit` target，无独立 scheme，须按 target 编译。
- [x] `manifest.json` 可解析；全部 Swift 文件括号平衡；
  视图使用的本地化 key 在 zh-Hans 与 en 两份 strings 里齐全（脚本核查通过）。
- [x] yt-dlp 参考版本 2026.11.23 已核实（GitHub Releases API）。
- [ ] **`swift build` / `swift test` 未跑**：本机无 Swift 工具链。
  请在有 Swift 的机器上跑 `./scripts/build-core-linux.sh`。
- [ ] **iOS framework 未编译**：本机无 Xcode。请在 macOS 上跑
  `./scripts/package-plugin.sh`（或等 GitHub Actions 的 macOS job）。
- [ ] **未在真机验证**：需在 iPhone 上装 Gnoix，把打包好的
  `.gnoixplugin` 放进 Documents/Plugins，重启后确认模块出现、解析、
  播放、下载可用。

在上述三项完成前，**不要把 0.1.0 当作已验证可用的发布**。

## 许可 / License

本仓库原创 Swift 代码为 **MIT**（见 [LICENSE](LICENSE)）。
yt-dlp 本身为 **Unlicense**，其源码**不在**本仓库内；本插件只是概念移植，
不构成对 yt-dlp 的再分发。Innertube 调用使用的 API Key 是 YouTube 网页
自带的公开 Key，仅授权 player 调用，不是用户凭证。
