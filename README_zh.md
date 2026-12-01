中文 | [English](README.md)

<p align="center">
  <img src="Assets/app-icon.png" width="128" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  面向 macOS 与 Windows 的灵动岛风格工具中心。<br>
  X Island 的配套应用 — 媒体、日历、笔记、文件架尽在指尖。
</p>

> 下载、文档与更新：<https://www.imagentx.top/zh/products/xnook>

## 下载

| 平台 | 版本 | 系统要求 | 下载 |
| --- | --- | --- | --- |
| macOS | 1.5.0（Latest） | macOS 14.0 或更高版本 | [XNook-1.5.0.dmg](https://github.com/Meteorkid/XNook/releases/download/v1.5.0/XNook-1.5.0.dmg) |
| Windows | 0.5.1（Pre-release） | Windows 10 1809+ x64、WebView2 | [XNook_0.5.1_x64-setup.exe](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) |

Windows 0.5.1 目前是 Pre-release，安装包使用本地自签名证书，Windows SmartScreen 可能提示“未知发布者”。macOS 1.5.0 是当前 Latest。

## 演示

<p align="center">
  <img src="Assets/demo.gif" width="560" alt="XNook 演示">
</p>

| 收起状态 | 展开状态 | 切换到 X Island |
|:-------:|:-------:|:--------------:|
| <img src="Assets/screenshots/collapsed.png" width="220" alt="收起状态"> | <img src="Assets/screenshots/expanded.png" width="220" alt="展开状态"> | <img src="Assets/screenshots/switch.png" width="220" alt="切换"> |

## 功能介绍

XNook 以紧凑的药丸形状悬浮在屏幕顶部。点击或双指下滑展开，悬停展开可在设置中开启。概览显示常用信息，顶部标签可切换到单个工具的完整详情。

**核心功能：**

- **媒体播放** — 显示当前播放的标题、艺人、专辑与封面，支持播放/暂停和切歌，点击封面回到来源应用。通过系统 Now Playing 接口接入，覆盖 QQ 音乐、网易云音乐、哔哩哔哩等主流客户端，以及 Safari / Chrome 中播放的网页音视频；Apple Music 和 Spotify 额外使用 AppleScript 校准进度和封面。可在设置中锁定媒体来源，避免多个播放器同时打开时串台
- **日历 Widget** — 进行中与即将开始的日程优先展示，可查看所选日期的全部安排，系统日历变化后自动刷新
- **笔记 Widget** — 全部列表、标题与正文搜索、重命名、删除撤销，支持 Markdown / TXT 导出
- **文件架** — 拖放文件，快速访问
- **NookFlow** — 手动或从日程开始任务，关联笔记和文件，结束后从历史详情重新打开资料
- **自适应面板** — 概览按宽度排列工具，详情使用完整宽度，长内容可滚动访问
- **键盘操作** — 展开后 ⌘0 返回概览，⌘1–4 切换已启用工具，⌘N 新建笔记，Esc 返回或收起
- **动效偏好** — 遵循应用与系统的“减少动态效果”，暂停装饰动画和文字滚动
- **应用切换** — 双指滑动在 XNook 和 X Island 之间切换
- **多显示器** — 自动跟随鼠标在屏幕间切换
- **刘海适配** — 专为 MacBook 刘海屏设计
- **触控板手势** — 双指下滑展开面板（可配置）
- **果冻动画** — 鼠标进入药丸时的弹性动效，强度可调（弱/中/强）
- **磁吸效果** — 药丸在鼠标靠近时水平吸附偏移
- **透明光标** — 悬停药丸时隐藏系统光标，离开恢复
- **偏好设置** — 在设置窗口自定义行为（⌘,）

**即将推出：**

- 快捷指令集成
- 摄像头镜像 Widget
- 蓝牙设备显示
- 流体渐变动画

## Windows 客户端

Windows 客户端位于 [`windows/`](windows/README.md)，共享媒体、日历、笔记、文件架和 NookFlow 主流程，并增加 12 列画布、本地实时字幕、X Island 切换，以及与 macOS 相同的服务端授权服务：新设备可申请 14 天试用，付费授权最多绑定 3 台设备，离线租约最长 7 天。

Windows 0.5.1 可从 [Windows Release](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1) 下载；构建和验收说明见 [`windows/README.md`](windows/README.md)。

## 构建要求

| 平台 | 运行要求 | 本地构建 |
| --- | --- | --- |
| macOS | macOS 14.0 或更高版本 | Xcode 15.0 或更高版本 |
| Windows | Windows 10 1809+ x64、WebView2 | Node.js 22、Rust 1.89+、MSVC C++ Build Tools |

完整操作流程、隔离测试和常见问题见 [工作流指南](docs/WORKFLOWS.md)。

## 安装

### macOS

#### 方式一：构建应用包

```bash
chmod +x build-app.sh
./build-app.sh
open ".build/X Nook.app"
```

推荐使用此方式在本地运行 XNook，因为生成的应用包会包含
`Info.plist` 中必需的隐私权限说明。

#### 方式二：开发构建

可在 Xcode 中打开 `Package.swift` 浏览代码，或仅执行编译检查：

```bash
swift build
```

### Windows

从 [Windows Release](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1) 下载 `XNook_0.5.1_x64-setup.exe`，或从源码构建：

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File scripts/build-windows.ps1
```

## macOS 项目结构

```
XNook/
├── App/
│   ├── XNookApp.swift              # 入口
│   └── AppDelegate.swift           # 应用委托
├── Core/
│   ├── NotchWindow.swift           # 自定义窗口管理
│   ├── NotchDetector.swift         # 刘海检测
│   ├── AppSwitcher.swift           # 应用切换
│   ├── IslandSizeCalculator.swift  # 岛屿尺寸计算
│   ├── IslandStyle.swift           # 岛屿样式
│   ├── NotchShapeGeometry.swift    # 刘海形状几何
│   └── SingleInstanceLock.swift    # 单实例锁
├── Features/
│   ├── NotchContentView.swift      # 主界面
│   ├── MediaWidget/                # 媒体播放
│   ├── CalendarWidget/             # 日历集成
│   ├── NotesWidget/                # 笔记编辑器
│   └── TrayWidget/                 # 文件架
├── Localization/
│   └── L10n.swift                  # 多语言
└── Settings/
    └── SettingsView.swift          # 偏好设置
```

Windows 客户端使用 Tauri + Rust，代码位于 `windows/src-tauri`；项目结构、兼容性说明与构建步骤见 [`windows/README.md`](windows/README.md)。

## 版本命名

- macOS：Release 标题为 `XNook macOS <版本>`，标签为 `v<版本>`（当前为 `XNook macOS 1.5.0`、`v1.5.0`）
- Windows：Release 标题为 `XNook Windows <版本>`，标签为 `windows-v<版本>`（当前为 `XNook Windows 0.5.1`、`windows-v0.5.1`）

标题中始终写明平台与版本；不要把两个平台的下载文件混进同一个 Release 标题。

## 相关项目

- [X Island](https://github.com/Meteorkid/XIsland) — AI 编程助手监控器
- [NotchNook](https://lo.cafe/notchnook) — 原版 Notch 工具中心（闭源）

## 许可证

源码可用、非商业许可证，具体约定见 [LICENSE](LICENSE)。

## 贡献

欢迎贡献！请随时提交 Pull Request。
