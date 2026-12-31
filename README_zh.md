<p align="center">
  <img src="Assets/app-icon.png" width="88" alt="XNook">
</p>

<h1 align="center">XNook</h1>

<p align="center">
  <strong>把音乐、日历、笔记、文件和正在做的事放在屏幕顶端。</strong><br>
  展开小岛处理任务，收起后看歌词、提醒或一项常驻读数。
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/tag/v2.1.0"><img src="https://img.shields.io/badge/macOS-2.1.0-171717?logo=apple&logoColor=white" alt="macOS 2.1.0"></a>
  <a href="https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1"><img src="https://img.shields.io/badge/Windows-0.5.1%20Pre--release-2563eb?logo=windows&logoColor=white" alt="Windows 0.5.1 Pre-release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Non--commercial-565260" alt="Source-available, non-commercial"></a>
</p>

<p align="center">
  <a href="https://github.com/Meteorkid/XNook/releases/download/v2.1.0/XNook-2.1.0.dmg"><strong>下载 macOS 版</strong></a> ·
  <a href="docs/guide.zh-CN.md">使用手册</a> ·
  <a href="https://www.imagentx.top/zh/products/xnook">产品页</a> ·
  <a href="https://www.imagentx.top/zh/products/xnook/community">产品社区</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="README.md">English</a>
</p>

开会前，把设计稿拖到文件托盘。会议开始时，从日历建立任务，顺手关联笔记、文件和网页。会后点「结束任务」，下次从「最近任务」就能找到这套资料。**XNook** 把这些操作集中在屏幕上沿的可编辑面板里。

![XNook 2.0 六组件概览，包含媒体、日历、文件托盘、笔记、当前任务与最近任务](Assets/screenshots/v2/overview-zh.png)

*macOS 2.0 原生面板，用示例资料展示自定义的两行三列布局。你也可以只留一个组件。*

[安装与升级](#安装与升级) · [六个组件](#六个组件) · [六款插件](#六款官方插件) · [布局](#布局与个性化) · [常见问题](#常见问题) · [开发与许可](#开发与许可)

## 安装与升级

| 平台 | 下载 | 适用环境 |
| --- | --- | --- |
| macOS 2.1.0 正式版 · 7.7 MiB | [XNook-2.1.0.dmg](https://github.com/Meteorkid/XNook/releases/download/v2.1.0/XNook-2.1.0.dmg) · [校验文件](https://github.com/Meteorkid/XNook/releases/download/v2.1.0/SHA256SUMS-2.1.0.txt) | Apple Silicon，macOS 14 或更高版本 |
| Windows 0.5.1 预发布 | [x64 安装包](https://github.com/Meteorkid/XNook/releases/download/windows-v0.5.1/XNook_0.5.1_x64-setup.exe) · [校验文件与 SBOM](https://github.com/Meteorkid/XNook/releases/tag/windows-v0.5.1) | Windows 10 1809 或更高版本，WebView2 |

<details>
<summary>SHA-256 · macOS 2.1.0 / Windows 0.5.1</summary>

```text
b2bc9cbcfb51cfe4c0b1ec43c7b6432a5c13fddfa1097111b91bb4ce4f349ea8  XNook-2.1.0.dmg
0b37bdd5f08bb421c239990534b7c3b98bbff26770349975a973a27146558ebc  XNook_0.5.1_x64-setup.exe
```

</details>

**从 2.0.1 或更早版本升级**　建议本次手动安装 [2.0.2](docs/releases/2.0.2.md)，让后续更新使用修复后的助手。如果更新结束后应用没有重新打开，从「应用程序」启动并确认版本。以后可以在「设置 → 关于」点击「下载并安装」。

1. 下载 DMG 和同版本校验文件，放在同一目录。进入该目录运行 `shasum -a 256 -c SHA256SUMS-2.1.0.txt`，确认文件显示 `OK`。
2. 退出旧版，打开 DMG，将 `X Nook.app` 拖至「应用程序」，按提示替换。推出磁盘映像后从「应用程序」启动。官方包使用本地自签名，尚未经过 Apple 公证。
3. 按提示联网开始试用或激活。单击小岛或将指针停在小岛上双指下滑。点齿轮打开设置，搜索功能名称可直达开关。
4. 先试一次「快速记录 → 待办」，再试「设置 → 显示 → 插件集市 → 添加与管理」。默认无需配置订阅源或全局快捷键。

[首次安装与回退](docs/guide.zh-CN.md#第一次打开) · [Windows 安装与构建](windows/README.md) · [截图与录屏](Assets/README.md)

## 六个组件

组件是面板中可以移动、缩放和隐藏的卡片。下表按工作顺序排列，点击名称可查看每个组件的使用步骤。

| 组件 | 在概览中 | 打开详情或操作菜单后 |
| --- | --- | --- |
| [媒体](docs/guide.zh-CN.md#媒体) | 看封面、歌曲、专辑和艺人，切歌或暂停 | 在设置中选择播放器来源，按播放器能力拖动进度，检查同步或纯文本歌词。可重查歌词，以 0.1 秒为单位校正全局偏移 |
| [日历](docs/guide.zh-CN.md#日历) | 查看所选日期，双指横滑日期条连续跨月 | 查看全天、跨日和已结束日程，跳转系统日历编辑，或从一场会议开始任务 |
| [笔记](docs/guide.zh-CN.md#笔记) | 新建或打开最近的笔记 | 同时搜索标题与正文，自动保存，撤销删除，导出 Markdown 或 TXT，关联到任务 |
| [文件托盘](docs/guide.zh-CN.md#文件托盘) | 拖入多份文件，有任务时可只关联当前任务 | 打开、在 Finder 定位、复制和拖出。点图钉连续整理，离开后恢复自动收起。移除引用不删除原件 |
| [当前任务](docs/guide.zh-CN.md#当前任务) | 从标题、日程或待办启动，查看已用时间 | 关联一篇笔记、最多 50 个文件和 20 个网页。设置 1–1440 分钟的预计用时，到时提醒，手动结束 |
| [最近任务](docs/guide.zh-CN.md#最近任务) | 按结束顺序回看任务，配置显示 1–5 条 | 打开全部历史，回看计划、实际起止时间和资料。隐藏组件保留记录 |

### 用 NookFlow 准备一次评审

1. **先收集**　右键小岛选「快速记录」，选择待办、笔记或链接。链接可存入笔记，也可直接关联到进行中的任务。试用[两条待办的 JSON 示例](docs/examples/review-inbox.json)。
2. **再开始**　在待办收件箱点「开始」，或点日历事件旁的启动按钮。一次只有一项进行中的任务，待办收件箱负责存放尚未开始的事项。
3. **把材料放在一起**　把文档拖到岛上，选「仅关联当前任务」。在「任务资料」中添加评审网址、关联笔记并设置 25 分钟预算。
4. **结束后回查**　到时提醒不会替你结束任务。点「结束任务」后，从历史里找回资料。托盘保存的是引用，原始文件仍需自行保管。

[快速记录和待办](docs/guide.zh-CN.md#快速记录) · [任务资料](docs/guide.zh-CN.md#当前任务) · [进阶工作流](docs/WORKFLOWS.md)

## 六款官方插件

在「发现」中点名称预览，点「添加」即可在概览显示。在「已添加」中，系统插件点「管理」，时钟和倒计时点 ⓘ，进入详情勾选「常驻小岛」。更换常驻会先确认，点常驻行可直达该作品。媒体信息、歌词、实时字幕和活动提示优先显示。

| 插件 | 显示内容与用途 |
| --- | --- |
| [双城时钟](docs/guide.zh-CN.md#双城时钟) | 默认上海与纽约。可搜索城市、交换顺序，按当地时区和夏令时比较时间、日期与跨日关系 |
| [项目倒计时](docs/guide.zh-CN.md#项目倒计时) | 给长期交付设置名称和截止日期，可选 1、7、30 天。按分钟更新，独立于单次任务的时间预算 |
| [CPU 占用](docs/guide.zh-CN.md#cpu-占用) | 查看两次采样之间全机所有核心的平均占用率 |
| [内存](docs/guide.zh-CN.md#内存) | 对比估算已用内存、物理总量和比例。内存压力仍可在系统活动监视器查看 |
| [电池](docs/guide.zh-CN.md#电池) | 查看内置电池的剩余电量和充电状态。没有内置电池时显示不可用 |
| [网速](docs/guide.zh-CN.md#网速) | 分别显示活跃 Wi-Fi 和以太网的合计下载、上传速率，避免重复计入 VPN 虚拟接口 |

官方目录随应用离线分发。系统状态只在本机按需采样，多个可见位置共用读数。CPU 和网速首次出现时需等两次采样。社区目录是独立的可选订阅。外部作品仍限时钟和倒计时模板，不能执行第三方代码。

| 插件集市 | 布局集市 |
| :---: | :---: |
| [![六款官方插件](Assets/screenshots/v2/catalog-zh.png)](docs/native-plugins.md) | [![四套精选布局](Assets/screenshots/v2/gallery-zh.png)](docs/layout-gallery.md) |

[插件管理](docs/native-plugins.md) · [制作作品](docs/plugin-authoring.md) · [维护签名目录](docs/plugin-catalog-format.md)

## 布局与个性化

- **改布局**　点顶栏的「编辑布局」。单击选中，拖标题移动，拖右下角缩放，最后保存。12 列画布支持 1/3、半宽、2/3、整行。窄窗口会换行，保留宽屏设置。
- **保存多套方案**　从标准三组件、专注任务、轻量媒体开始，或在布局集市预览四套精选方案。可保存 50 套命名布局，分享 JSON 或撤销最近一次切换。[导入清爽三栏示例](docs/examples/quiet-trio.xnook-layout.json)
- **调尺寸与背景**　分别设置普通岛、歌词岛和展开面板。展开高度可自动贴合或设上限。岛体支持纯黑、浅色和受系统版本限制的液态玻璃。媒体卡片可选关闭、封面柔光或动态模糊。
- **收起时**　可显示歌曲、歌词、字幕、活动或常驻插件。自定义 GIF 可替换音柱。暂停音乐时停止动画并保留封面，退出播放器后清除旧封面。

### 手势、提醒与联动

| 场景 | 操作 |
| --- | --- |
| 打开和返回 | 单击、双指下滑或按需开启悬停。`Esc` 从详情回概览，再按一次收起 |
| 键盘操作 | 面板获得焦点后，`⌘0` 回概览，`⌘1–4` 打开相应工具，`⌘N` 新建笔记，`⌘S` 保存 |
| [实时字幕](docs/guide.zh-CN.md#实时字幕) | 选择语音、画面文字或音乐歌词的优先方式。QuickTime 本地文件可选预转写 |
| [短提示与 Claude Code](docs/guide.zh-CN.md#提醒与联动) | 分别设置日程文字、声音和勿扰时段。接入 Claude Code 时将 Stop 配置合并到已有 hooks 中 |
| [X Island](https://github.com/Meteorkid/XIsland) | 开启联动，在收起的小岛双指横滑切换。目标应用没有启动时会尝试打开它 |
| 多屏与全屏 | 设置跟随鼠标、在所有空间显示和全屏隐藏。可单独设置无操作自动收起时间 |

## 常见问题

| 现象 | 先检查 |
| --- | --- |
| 安装后只看到另一座岛 | 在菜单栏选择显示 X Nook，检查启动偏好和「设置 → 授权」 |
| 只想保留一张卡 | 隐藏其他组件，再检查待办入口和已安装插件各自的「显示在概览」 |
| 常驻插件不见了 | 看是否有歌词、媒体行、字幕或短提示占用同一行。停用再启用后需重新设为常驻 |
| 歌词未出现或时间不准 | 先看「歌词与校正」中的来源状态。纯文本没有时间轴，错版需要重查，整体快慢可调偏移 |
| 已授权日历但没有事件 | 检查完全访问和所选日期，再确认系统日历中有对应事件 |

[完整故障排查](docs/guide.zh-CN.md#故障排查) · [权限与本地数据](docs/guide.zh-CN.md#权限和数据)

## 平台、数据与授权

| 能力 | macOS 2.1.0 | Windows 0.5.1 预发布 |
| --- | --- | --- |
| 面板 | SwiftUI + AppKit，适配刘海与菜单栏 | Tauri 2 + Rust + TypeScript，透明 Win32 窗口，默认画布 |
| 媒体和日历 | Now Playing，Apple Music 与 Spotify 额外校准，EventKit 日历 | SMTC 播放会话，本地 `.ics` 或公网 HTTPS 日历订阅 |
| 笔记和文件 | 本地笔记、导出、安全作用域书签 | 本地笔记、导出、路径引用 |
| 任务和布局 | NookFlow、12 列画布、布局与插件集市 | NookFlow、12 列画布与布局方案。六款官方插件属于 macOS |
| 字幕 | 系统音频、画面 OCR、歌词及可选预转写 | WASAPI 和本地 SAPI 听写 |
| 联动 | URL Scheme 和分布式通知 | `link-v1` 文件协调，Claude Code 使用本机回环接口 |

<details>
<summary>Windows 界面与安装说明</summary>

![Windows 画布](Assets/screenshots/windows-overview.webp)

安装包采用本地自签名，SmartScreen 可能显示未知发布者。核对发布页的 SHA-256 后再决定是否运行。Windows 日历不直连 Microsoft 或 Google 账号，不导入 `VTODO`。本轮只发布 macOS。

[画布](Assets/screenshots/windows-canvas.webp) · [笔记](Assets/screenshots/windows-notes.webp) · [日历](Assets/screenshots/windows-calendar.webp) · [NookFlow](Assets/screenshots/windows-flow.webp) · [Windows 兼容性](windows/COMPATIBILITY.md)

</details>

笔记、待办、任务资料、布局与插件配置保留在本机。歌词查询会向 LRCLIB 发送匹配所需的曲目信息。语音识别可能因系统或语言支持情况使用 Apple 的网络服务，画面识别可能包含屏幕下方其他窗口的文字。[字幕隐私说明](docs/guide.zh-CN.md#实时字幕)。激活与续验、更新检查、手动刷新社区目录等功能需要联网。布局分享不包含笔记、任务、日历内容、书签或插件设置。

官方构建支持 7 天试用，买断价 ¥9.9，最多绑定 3 台设备，可解绑换机。离线授权期限最长 7 天。到期保留本地数据，macOS 仍可从授权入口激活或导出数据。限时授权请以显示的实际到期时间为准。

## 开发与许可

在 macOS 上使用已初始化的 Xcode 工具链。应用要求 macOS 14 或更高版本，部分字幕和材质功能需要更新的系统和 SDK。以下命令使用独立的临时目录。

```sh
scratch=$(mktemp -d)
swift build --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
swift test --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
```

若书签测试需要签名宿主，请按[验证指南](docs/WORKFLOWS.md#验证)运行。制作完整应用包还需提供授权服务对应的公开验证密钥 `SOFTWARE_LICENSE_PUBLIC_KEY`。脚本默认拒绝缺少公钥的构建。详见[构建与包校验](docs/WORKFLOWS.md)。Windows 的工具链和命令见 [Windows README](windows/README.md)。

| 路径 | 用途 |
| --- | --- |
| [App](Sources/XNook/App) · [Core](Sources/XNook/Core) | 启动、窗口、联动、布局、插件存储和系统采样 |
| [Features](Sources/XNook/Features) · [Settings](Sources/XNook/Settings) | 六组件、插件、字幕、设置搜索和权限 |
| [Resources](Sources/XNook/Resources) | 官方插件索引、示例、布局目录和媒体桥接资源 |
| [Tests](Tests) · [scripts](scripts) | 单元测试、原生渲染验收、签名与安装校验 |
| [Windows](windows) · [文档索引](docs/README.md) | 独立客户端、架构资料和维护手册 |

本仓库采用[源码可用、非商业许可](LICENSE)。官方构建的激活与支持不授予源码再分发、公开分叉或商业集成权。请遵守许可条款，提交代码或商谈商业授权前联系 [作者](mailto:meteor@stu.gpnu.edu.cn)。

[反馈问题](https://github.com/Meteorkid/XNook/issues)时请附版本、系统、复现步骤和脱敏截图。请勿附上激活码、账户凭据或私人文件。
