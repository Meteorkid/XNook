中文 | [English](README.md) | [文档索引](docs/README.md) | [截图与录屏](Assets/README.md)

<p align="center">
  <img src="Assets/app-icon.png" width="112" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  <strong>面向 macOS 与 Windows 的灵动岛式工具中心。</strong><br>
  音乐、日历、笔记、文件架、专注任务与 12 列画布，都收在屏幕顶端的一块面板里。
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/tag/v1.6.8"><img src="https://img.shields.io/badge/macOS-1.6.8%20%E6%9C%80%E6%96%B0%E7%89%88-111111?logo=apple&logoColor=white" alt="macOS 1.6.8 最新版"></a>
  <a href="https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1"><img src="https://img.shields.io/badge/Windows-0.5.1%20%E9%A2%84%E5%8F%91%E5%B8%83-0ea5e9?logo=windows&logoColor=white" alt="Windows 0.5.1 预发布"></a>
  <img src="https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS%2014%2B%20%7C%20Windows%2010%201809%2B-4b5563" alt="平台要求">
  <img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-%E6%BA%90%E7%A0%81%E5%8F%AF%E7%94%A8%20%C2%B7%20%E9%9D%9E%E5%95%86%E4%B8%9A-7c3aed" alt="源码可用，非商业许可">
</p>

<p align="center">
  <a href="https://www.imagentx.top/zh/products/xnook">产品页</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="docs/WORKFLOWS.md">工作流</a> ·
  <a href="windows/README.md">Windows 文档</a>
</p>

XNook 把一小块始终可用的区域留在屏幕顶端。它不是点一下就消失的启动器：你正在做的事、正在播放的音乐、下一场日程、刚写下的笔记和要用的文件，都留在同一个位置；不需要时，它收成一颗安静的胶囊。

这个项目有两个原生客户端，而不是把一套界面简单搬到另一个平台。macOS 端使用 Swift、SwiftUI 和 AppKit，围绕支持刘海的 `NSPanel` 构建；Windows 端使用 Tauri 2、Rust 和 TypeScript，围绕透明 Win32 窗口构建。两端共享同一套交互模型、本地优先的数据模型和服务端授权体系。

## 截图

<p align="center">
  <img src="Assets/screenshots/macos-overview.webp" width="100%" alt="XNook macOS 1.5.0 的音乐、日历和文件架">
</p>

<p align="center"><sub>macOS 1.5.0 —— 屏幕顶端的音乐、日历与文件架。</sub></p>

<p align="center">
  <img src="Assets/screenshots/windows-overview.webp" width="100%" alt="XNook Windows 0.5.1 画布首页、当前任务与最近任务">
</p>

<p align="center"><sub>Windows 0.5.1 —— 以画布为首页，当前任务和最近任务都在同一面里。</sub></p>

| Windows · 12 列画布 | Windows · 笔记 |
|:--:|:--:|
| <img src="Assets/screenshots/windows-canvas.webp" width="100%" alt="XNook Windows 画布编辑"> | <img src="Assets/screenshots/windows-notes.webp" width="100%" alt="XNook Windows 笔记编辑"> |

| Windows · 日历 | Windows · NookFlow |
|:--:|:--:|
| <img src="Assets/screenshots/windows-calendar.webp" width="100%" alt="XNook Windows 日历"> | <img src="Assets/screenshots/windows-flow.webp" width="100%" alt="XNook Windows NookFlow"> |

## 下载

**macOS 1.6.8** 在插件集市「发现」页提供六款官方插件。双城时钟、项目倒计时、CPU 占用、内存、电池和网速均可离线浏览，一键添加到概览。[完整更新说明](docs/releases/1.6.8.md) · [校验文件](docs/releases/SHA256SUMS-1.6.8.txt)

macOS 安装包适用于 Apple Silicon，使用本地自签名，尚未经过 Apple 公证。

| 平台 | 版本 | 安装包 | 大小 | 状态 | 系统要求 |
|---|---|---|---|---|---|
| macOS | 1.6.8 | [XNook-1.6.8.dmg](https://github.com/Meteorkid/XNook/releases/download/v1.6.8/XNook-1.6.8.dmg) | 7.5 MiB | 最新版 | macOS 14.0 或更高 |
| Windows | 0.5.1 | [XNook_0.5.1_x64-setup.exe](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) | 4.2 MiB | 预发布 | Windows 10 1809+ x64、WebView2 |

Windows 0.5.1 安装包目前使用本地自签名证书，不是正式商业代码签名。Windows SmartScreen 可能提示“未知发布者”；请先核对 SHA-256，再决定是否运行。

<details>
<summary>校验下载</summary>

```text
4efc1ee33d2c339a410ceb95529fc6092265c5be9a02a0c21c932bed62e11543  XNook-1.6.8.dmg
0b37bdd5f08bb421c239990534b7c3b98bbff26770349975a973a27146558ebc  XNook_0.5.1_x64-setup.exe
```

Windows Release 还提供 SBOM 和 [`SHA256SUMS.txt`](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/SHA256SUMS.txt)，其中包含安装包与两份 SBOM 的哈希。

</details>

## 功能

### 岛体与交互

收起时，它是一颗贴在屏幕顶端、对齐刘海或菜单栏的窄胶囊。点击胶囊，或用双指下滑，就能展开。悬停展开、果冻回弹、磁吸、隐藏光标、展开后的自动收起延迟都可调。窗口可以跟随鼠标跨显示器、在所有虚拟桌面显示，或在前台应用全屏时自动隐藏。

面板不强迫所有工具挤进一块固定网格。它可以显示概览、单个工具详情，或 12 列画布。Windows 默认把画布作为首页，同时保留经典概览。两端都支持窄面板、滚动内容、深色/浅色外观和“减少动态效果”。

### 音乐与媒体

XNook 读取系统 Now Playing 会话，而不是要求每个播放器开放私有 API。播放/暂停、上一首/下一首、跳转、封面、曲名、歌手、专辑和进度都留在面板里。来源选择器可以锁定指定播放器；播放器退出时会明确显示离线，不会静默切到另一个来源。

同步歌词来自 LRCLIB，按曲名、歌手和时长严格校验，并支持磁盘缓存。面板可以从封面边缘取色，使用静态柔光或随播放缓慢漂移的动态模糊；收起胶囊可以轮播曲目、歌词或实时字幕。

macOS 以 MediaRemote 为主来源，Apple Music 和 Spotify 再用 AppleScript 校准；QQ 音乐、网易云音乐、哔哩哔哩和浏览器会话也可能出现在系统 Now Playing 里。Windows 使用系统 SMTC，具体播放器是否支持控制取决于它向 SMTC 发布的能力。

### 日历

macOS 使用 EventKit：多日历、今天/即将开始过滤、月历浏览、跨日与全天事件、提醒事项，以及跳转到系统日历编辑。权限状态集中在权限中心里，不会只留下一个“空白日历”。

Windows 使用本地 `.ics` 文件和可选的 HTTPS ICS 订阅，支持 `RRULE`、`EXDATE`、`RECURRENCE-ID`、`VTIMEZONE`、跨日/全天事件、提醒、勿扰时段和来源颜色。HTTPS 订阅只允许公网 443、拒绝私网地址和重定向。Windows 不直连 Microsoft/Google 账户，也不导入 `VTODO` 提醒。

### 笔记

笔记是本地 Markdown/纯文本文档，支持标题和正文编辑、跨字段搜索、自动保存、删除后撤销，以及 Markdown/TXT 导出。没有账号，也没有云同步。读取失败会保留原件并进入保护状态；保存失败会保留草稿，提供重试或明确放弃。

笔记编辑器同时也是 NookFlow 的上下文仓库：任务可以保存启动时所用笔记的快照，任务结束后仍能重新打开，即使笔记列表后来发生了变化。

### 文件架

把文件拖到面板上，它只保存引用，不复制文件。每一项都能打开、在文件管理器中定位、复制路径，或拖进其他应用。缺失文件和不可读路径按项报告，不会阻塞整个文件架。macOS 使用安全作用域书签，Windows 使用绝对路径；从文件架移除条目不会删除原文件。

### macOS 官方插件

打开「设置 → 显示 → 插件集市 → 添加与管理」，点插件名称预览，或点「添加」直接放到概览。在「已添加」中可以停用、移除或选择一款常驻小岛。歌词、字幕与活动提醒优先显示。

系统读数只保留在本机。不同位置的可见卡片共享读数，最后一个显示位置消失后，停止采集对应指标。社区订阅与本地导入仍可使用。[插件使用指南](docs/native-plugins.md)

### NookFlow

NookFlow 是把其他工具串起来的专注层。你可以手动开始任务，也可以从日历事件开始；关联笔记和文件架资料，设置计划结束时间，完成后结束任务。当前任务会出现在画布和收起胶囊里；结束后进入历史，保留真实开始/结束时间和资料快照。

它让 XNook 不像五个彼此独立的小组件，而更像一个工作现场：同一个笔记、文件和日程，可以从使用过它的任务里重新打开。

### 12 列画布

两端都提供 12 列画布和六个模块：音乐、日历、笔记、文件架、当前任务、最近任务。拖动卡片标题可以移动，拖右下角可以缩放，也可以用工具栏或方向键微调位置和尺寸。保存前会先解决碰撞，越界、重叠或非法布局会被原生存储校验拒绝。

内置三套模板：标准三组件、专注任务和轻量媒体。最多可保存 50 套命名方案（名称 40 字、方案库总大小 512 KiB），支持应用、改名、用当前布局更新和删除。Windows 的设置项 `canvasPrimary` 可以让画布作为启动首页；关闭后回到经典概览。

### 实时字幕

macOS 1.5.0 的字幕链路更深：系统音频、只针对全屏视频的画面 OCR、同步歌词，以及可选的 QuickTime 本地视频预转写。预转写用 `AVAssetReader` 最多读取播放位置之后 30 秒，把带时间轴的文本注入证据链，因此字幕可以在声音到达之前就准备好。所有处理都在本机；屏幕录制、语音识别和自动化权限统一由权限中心管理。

Windows 0.5.1 提供较轻的本地链路：WASAPI 回环捕获系统播放声音，能量端点切分语音，内置 `caption-worker.exe` 调用 Windows SAPI 离线听写。识别语言可跟随系统，或固定为中文/英文；输出设备也可以指定。音频只在内存中处理，临时 WAV 在识别后即用即删，不上传。中文准确率低于 macOS 的 SpeechAnalyzer 路径；画面 OCR、歌词证据和本地视频预转写没有复刻。

### X Island 与 Claude Code

XNook 是 X Island 的配套应用。macOS 通过 URL Scheme 和分布式通知交接显示权；Windows 通过 `link-v1` 在当前用户目录 `%LOCALAPPDATA%\Islands\link-v1` 的文件锁协调，不使用网络端口，也不需要管理员权限。标题按钮、横滑和设置入口都走同一套显示权事务：目标窗口真的显示出来之后，源窗口才隐藏。两个应用各启动一次完成路径登记；不支持 `link-v1` 的旧 X Island 包会明确报不兼容，而不是假装切换成功。

Claude Code 完成提示在 macOS 走 Unix socket，在 Windows 走 `127.0.0.1` 回环加一次性令牌。只接收 Stop 事件，不读取会话正文。设置页会显示监听状态，并可复制可直接合并的 Hook 配置。

### 隐私与授权

没有遥测。笔记、任务、文件引用、日历缓存和设置都留在本机。歌词查询只发送曲名、歌手、专辑和时长到 LRCLIB；更新检查只访问 GitHub Releases。诊断信息只有在你点击复制时才生成，且不包含笔记正文和文件内容。

两端共用同一套服务端授权模型：新设备可以开始 **7 天试用**，官方构建 **¥9.9 买断**（永久授权）。在软件内输入激活码即可激活；同一激活码最多绑定 **3 台设备**，可解绑换机。签名离线租约最长 7 天，已激活设备在该期限内可离线使用，联网后自动刷新。试用或授权到期后软件锁定功能，但**保留本地数据**，并保留激活入口（macOS 还可导出本地数据）。Windows 0.5.1 已把旧的离线 `XNK1` 授权码替换为 macOS 的 `MeteorLicenseCore` 租约模型；旧码只显示迁移提示，不再离线放行。

## 平台对比

| 能力 | macOS 1.6.8 | Windows 0.5.1 |
|---|---|---|
| 运行时 | Swift、SwiftUI + AppKit、原生 `NSPanel` | Tauri 2、Rust、TypeScript + WebView2 |
| 顶部表面 | 刘海感知面板，加入所有 Space/全屏空间 | 透明 Win32 窗口，支持 Acrylic 或纯色/浅色背景 |
| 媒体 | MediaRemote + AppleScript 校准 | Windows SMTC |
| 日历 | EventKit、多账户、提醒事项 | 本地 `.ics` + HTTPS ICS 订阅 |
| 笔记 | 本地 Markdown/纯文本、导出 | 同一套工作流，本地存储 |
| 文件架 | 安全作用域书签 | 绝对路径 |
| 画布 | 12 列、六模块、50 套方案 | 同一模型；画布默认作为首页 |
| 实时字幕 | 音频 + 全屏 OCR + 歌词 + 本地视频预转写 | WASAPI + SAPI 本地听写，部分对齐 |
| X Island 切换 | URL Scheme + 分布式通知 | `link-v1` 文件锁，无网络端口 |
| Claude Code | Unix socket | 回环端点 + 一次性令牌 |
| 全局快捷键 | 可配置 Carbon 热键 | 可配置 Win32 热键 |
| 分发 | DMG | NSIS 安装包，目前本地自签名 |

## 安装

### macOS

1. 下载 `XNook-1.6.8.dmg` 并打开。
2. 把 `X Nook.app` 拖进 `/Applications`。
3. 从“应用程序”启动。日历、自动化、屏幕录制或语音识别权限只在对应功能需要时申请。
4. 如果 macOS 阻止首次启动，打开 **系统设置 → 隐私与安全性**，对 `X Nook.app` 选择 **仍要打开**。
5. 需要重启才能生效的权限，用应用内“权限中心”处理：它会显示当前状态、打开正确的系统设置分页，并可以把应用图标浮到列表旁直接拖入。

建议从 `/Applications` 运行，因为 macOS 的隐私授权与安装身份绑定。从 `.build` 或备份目录再运行一份，可能产生第二套权限身份。

### Windows

1. 下载 `XNook_0.5.1_x64-setup.exe`。
2. 如需先检查下载，核对上面的 SHA-256。
3. 运行安装包。若 SmartScreen 提示“未知发布者”，只在哈希匹配后选择 **更多信息 → 仍要运行**。
4. 从开始菜单启动 XNook。安装包依赖 Microsoft Edge WebView2 Runtime；Windows 10/11 通常已自带，缺失时应用无法启动。
5. 开启实时字幕时，Windows 可能请求系统音频/麦克风授权。该功能默认关闭。

Windows 客户端的数据保存在 `%APPDATA%\top.imagentx.xnook.windows`；笔记和文件架引用都在本机，授权会话在同一数据目录的 `License/` 下。

## 从源码构建

### macOS

要求：macOS 14.0+、Xcode 15.0+（或匹配版本的 Command Line Tools），并已完成 Xcode 初始化。

```bash
./build-app.sh
open ".build/X Nook.app"
```

运行测试和仅编译构建：

```bash
swift test
XNOOK_BUILD_DMG=0 ./build-app.sh
```

`build-app.sh` 会生成带隐私描述、可用于本地运行和 DMG 打包的 `.app`。只做编译检查时 `swift build` 足够，但它不会生成可分发的 `.app`。

### Windows

要求：Windows 10 1809+ x64、Node.js 22、Rust 1.89+ 的 MSVC 工具链、Microsoft C++ Build Tools（桌面 C++ 工作负载）和 WebView2。

```powershell
cd windows
npm ci
npm run tauri -- dev

# 生产安装包
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1

# 检查
npm run check
npm test
npm run build
npm run test:e2e
cargo test --manifest-path src-tauri/Cargo.toml --no-default-features
cargo test --manifest-path crates/island-link/Cargo.toml
```

正式构建必须注入 `SOFTWARE_LICENSE_PUBLIC_KEY`；缺少公钥时 `scripts/build-release.ps1` 会拒绝生成付费发布包。没有注入公钥的开发包会显示“开发版”，不会假装已授权。

## 架构

### macOS

```
Sources/XNook/
├── App/                 # 入口、AppDelegate、生命周期
├── Core/                # NSPanel、刘海检测、布局模型、活动状态、
│                        # 双岛交接、权限、全局快捷键
├── Features/            # 面板外壳与六个组件
│   ├── MediaWidget/
│   ├── CalendarWidget/
│   ├── NotesWidget/
│   ├── TrayWidget/
│   ├── NookFlow/
│   └── Caption/
├── Licensing/           # 服务端租约、激活、到期窗口
├── Localization/
├── Settings/            # 设置、权限、背景、实时字幕状态
└── Resources/
Tests/                   # Swift 布局、存储、授权与 UI 测试
```

macOS 客户端把窗口层保持为原生：位于状态栏之上的 `NSPanel`、刘海感知形状、独立的展开布局模型，以及 `PanelLayoutStore`/方案库。系统能力通过 EventKit、MediaRemote、AVFoundation、Speech 和辅助功能桥接。正式 UI 不使用 Electron，也没有内嵌浏览器。

### Windows

```
windows/
├── src/                 # TypeScript 渲染层与 UI 状态
├── src-tauri/src/       # Rust 宿主：窗口、媒体、日历、授权、
│                        # 字幕、文件、快捷键、更新、存储
├── crates/island-link/  # link-v1 显示权交接协议
├── tools/caption-worker/# Windows SAPI 音频字幕工作进程
├── scripts/             # 构建、发布、SBOM、签名、性能预算
├── e2e/                 # 浏览器对齐测试
└── artifacts/           # 本地发布产物（不是源码）
```

Windows 客户端刻意使用平台栈：顶部表面用 Win32 窗口样式，媒体走 SMTC，字幕在独立 Rust 服务里管理，JSON 存储由原生校验保护。渲染层仍然是纯 TypeScript + CSS，因此可以在浏览器里验证 UI，而不会把“界面能显示”误当成原生媒体或文件操作已经验收。

两端各自保存平台状态，不共享数据库，也不会把 macOS 的安全作用域书签静默迁移成 Windows 路径；在另一个平台使用文件架时需要重新添加文件。

## 版本命名

- macOS：标题 `XNook macOS <版本>`，标签 `v<版本>`——当前为 **XNook macOS 1.6.8**，标签 `v1.6.8`。
- Windows：标题 `XNook Windows <版本>`，标签 `windows-v<版本>`——当前为 **XNook Windows 0.5.1**，标签 `windows-v0.5.1`。

所有当前 Release 标题都同时写明平台和版本；历史 macOS Release 也已统一为 `XNook macOS <版本>` 格式。标签方案保持不变，因为下载链接和更新检查都指向它。

## 当前限制

- Windows 0.5.1 仍是预发布：安装包为本地自签名，真实付费订单、第 4 台设备拒绝、管理员解绑换机等线上验收尚未完成。
- Windows 日历只支持本地 `.ics` 和公网 HTTPS ICS，不直连 Microsoft/Google 账户，也不支持 `VTODO` 提醒；Outlook/Calendar 用户需要先发布 ICS 地址。
- Windows 实时字幕使用本地 SAPI，中文等场景可能低于 macOS；画面 OCR、歌词证据和本地视频预转写目前只在 macOS 提供。
- X Island 切换要求两个应用都启动过一次完成登记，并且 X Island 实现 `link-v1`；0.1.3 及更旧的包不支持。
- macOS 权限按功能分别授予。全新安装，或从 `/Applications` 之外复制运行，可能需要重新授权。

## 文档

| 文档 | 内容 |
|---|---|
| [`docs/WORKFLOWS.md`](docs/WORKFLOWS.md) | macOS 交互、笔记、日历、NookFlow 与验证流程 |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 早期架构说明与模块布局 |
| [`windows/README.md`](windows/README.md) | Windows 构建、功能、验收与兼容性历史 |
| [`windows/COMPATIBILITY.md`](windows/COMPATIBILITY.md) | macOS 1.5.0 ↔ Windows 0.5.1 逐项对齐状态 |
| [`docs/licensing/windows-client.md`](docs/licensing/windows-client.md) | Windows 服务端租约、试用、激活与设备上限 |
| [`docs/trusted-release.md`](docs/trusted-release.md) | 签名、SBOM、安装升级验收与发布缺口 |
| [`CHANGELOG.md`](CHANGELOG.md) | 逐版本变更与验证记录 |
| [`docs/windows/windows-test-checklist.md`](docs/windows/windows-test-checklist.md) | Windows 人工验收清单 |

## 许可与反馈

XNook 采用 **源码可用、非商业许可**，这不是开源许可证。你可以阅读源码，并为个人学习、研究、安全评估或非商业测试在本机运行、报告缺陷。禁止再分发、转售、打包进其他产品、商业使用，或绕过/移除试用与授权校验。完整条款见 [LICENSE](LICENSE)。

¥9.9 买断支付的是**官方构建的激活与支持**，不包含源码权利、再分发权或商业使用权；商业使用需单独授权。

商业使用、定制开发或集成需要单独授权：**meteor@stu.gpnu.edu.cn**。

欢迎在 GitHub Issues 报告缺陷和兼容性问题。提交代码改动前请先联系作者；该许可证不允许公开分叉或再分发。

## 相关项目

- [X Island](https://github.com/Meteorkid/XIsland) —— AI 编程 Agent 监控与显示配套应用。
- [XNook 产品页](https://www.imagentx.top/zh/products/xnook) —— 下载、发布说明与截图。
