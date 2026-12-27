# XNook 工作流与验证指南

## 运行

安装正式版请看[使用手册](guide.zh-CN.md#第一次打开)。下文供维护者从仓库根目录构建。需要 macOS 14 或更高版本，以及含所需 SDK、已完成初始化的 Xcode 工具链。只做编译检查可使用 `swift build -Xswiftc -DXNOOK_DISABLE_PREVIEWS`。

完整应用包需要通过环境变量提供与授权服务匹配的 Ed25519 公钥，格式为 32 字节原始公钥的 Base64。不要在应用内放入私钥。打包脚本会优先使用已配置的 XNook 本地签名身份，否则使用临时签名。

```sh
test -n "$SOFTWARE_LICENSE_PUBLIC_KEY" || exit 1
export XNOOK_BUILD_DIR="$(mktemp -d)"
./build-app.sh
codesign --verify --deep --strict "$XNOOK_BUILD_DIR/X Nook.app"
```

点击药丸或双指下滑展开。悬停展开默认关闭，可在设置中开启。顶部“概览”显示任务与常用工具；选择工具标签进入完整详情，窄面板改用下拉导航。面板宽度变化时自动调整列数，最大高度只限制视口，内容仍可滚动访问。

## 应用内更新与发行包

「设置 → 关于」先读取 GitHub 最新正式版链接指向的版本标签，失败后尝试 GitHub API。自动检查只读取版本。用户选择「下载并安装」后，客户端按 `v主版本.次版本.修订号` 定位同版本安装包和校验清单。安装路径仅支持 `/Applications/X Nook.app` 或 `~/Applications/X Nook.app`，需要能在对应目录创建暂存文件。

发布前在干净提交上运行以下命令。需配置上述授权公钥和正式签名身份，打包脚本会先调用签名包中的助手执行客户端同等校验。使用 `XNOOK_LOCAL_TEST_DMG=1` 的开发镜像仅供本机测试，不可上传。更换发布证书前应先部署信任迁移方案。

```sh
export XNOOK_BUILD_DIR="$(mktemp -d)"
XNOOK_BUILD_DMG=1 ./build-app.sh
(cd "$XNOOK_BUILD_DIR" && shasum -a 256 -c SHA256SUMS-*.txt)
```

核对 `XNook-版本号.dmg` 和 `SHA256SUMS-版本号.txt` 一同上传到同一正式标签。DMG 的版本、签名身份、Hardened Runtime、构建提交及应用标识均须符合客户端要求。临时签名包或源码存在未提交更改的构建不能用于正式更新。

安装助手在旧进程仍运行时获取安装锁，确认镜像中的新版及 ZIP 备份可用。未收到就绪信号，或笔记保存失败，旧进程继续运行。正常退出后才交换同一文件系统上的两个应用目录。若新版无法启动或在启动检查期间退出，助手会尝试回退。进程仍在时不强制结束它。检查 `~/Library/Application Support/XNook Backups/Updates/` 可找回旧应用。程序备份不包含用户数据库或配置。

### 用已发布的安装包验证更新流程

先从已校验的旧版 ZIP 解压一份 `X Nook.app` 到独立目录，准备更高版本的正式 DMG 和对应校验文件。以下路径由本机测试环境提供。测试使用临时应用副本，实际执行镜像挂载、签名验证、备份、交换和回退。启动结果由测试注入，不会打开这两个应用。

```sh
export XNOOK_TEST_PREVIOUS_APP="/path/to/old/X Nook.app"
export XNOOK_TEST_UPDATE_DMG="/path/to/XNook-2.0.0.dmg"
export XNOOK_TEST_UPDATE_VERSION=2.0.0
export XNOOK_TEST_UPDATE_SHA256="$(awk 'NR==1 {print $1}' /path/to/SHA256SUMS-2.0.0.txt)"
swift test --scratch-path "$(mktemp -d)" -Xswiftc -DXNOOK_DISABLE_PREVIEWS \
  --filter 'OfficialReleaseTests|UpdateManagerTests|UpdateTransactionTests|SignedUpdateTests'
```

## 校验本机安装包

在准备安装的干净 Git 工作区构建。构建脚本会在签名前将源码提交写入应用，并在签名后输出整个应用包的 SHA-256 指纹和旁边的 `X Nook.app.provenance.json`。

```sh
commit=$(git rev-parse HEAD)
./build-app.sh
python3 scripts/verified-app-install.py --verify-only "$XNOOK_BUILD_DIR/X Nook.app" \
  --commit "$commit" --sha256 '<构建输出的 App SHA-256>'
```

预期提交取自你准备安装的源码，预期哈希取自对应构建输出。校验会核对包内提交、当前本地 `main` 的历史、完整包指纹和签名。有需要时可用 `--require-commit` 加查指定修复。未提交改动或源码归档仍可用于开发构建，这类包会带不可用于验证安装的标记。

以上命令用于验证当前开发提交。若发布后主线又新增了 README、校验文件等提交，标签可能早于当前主线，脚本将拒绝该标签。正式版用户应核对对应 GitHub Release 的 DMG 和校验文件，按[安装指南](guide.zh-CN.md#第一次打开)操作。

安装已通过开发校验的候选包前，先备份并退出 XNook。把同一命令的 `--verify-only` 改为 `--install`。脚本复验暂存包后替换 `/Applications/X Nook.app`，并输出旧包的备份位置。

## 操作流程

### 笔记

1. 在概览点击新建或“查看全部”，也可进入“笔记”标签。
2. 详情搜索同时匹配标题和正文；点击任意笔记打开完整编辑器。
3. 标题和正文自动保存，完成或切换工具时会刷新待保存内容。
4. 删除后可撤销最近一次删除，恢复原位置和最新草稿。
5. 在编辑器中选择导出 Markdown 或 TXT，保存对话框由用户决定目标位置。两种格式都保留原文，TXT 不自动清除 Markdown 标记。

读取失败时保留原件并进入保护状态。通过警告图标可重试，或先保留原件副本再恢复使用。保存失败会保留草稿；退出时默认返回，只有明确选择“不保存并退出”才放弃未保存内容。

### 日历

第一次使用时点击授权按钮；打开概览不会反复请求权限。概览优先展示今天尚未结束的日程，点击“查看全部”进入所选日期的完整列表。浏览其他日期时保留当天全部时间顺序。

系统日历变更、应用返回前台、跨日与时区变化会触发刷新。若正在浏览今天，跨日后跟随新的今天；浏览历史日期则保持选择。可从详情打开系统日历进行编辑。

### NookFlow

1. 在概览输入任务名称并开始，或点击日历事件的开始按钮。
2. 创建关联笔记后直接进入编辑器；已关联时点击按钮重新打开笔记。
3. 将资料拖入文件架，再关联到当前任务。新关联保存独立文件引用。
4. 结束任务后，从最近任务或全部历史打开详情，重新查看笔记和文件。

清理文件架不会删除新任务中保存的文件引用。旧任务只有文件 ID 时，仍通过文件架尝试打开；旧引用已不在文件架或原文件不可用时会显示提示，不删除历史记录。任务历史读取失败时禁止覆盖原件，修复存储后可以重新读取。

## 键盘与动效

快捷键作用于已经展开并获得键盘焦点的面板，不是系统全局快捷键。

| 快捷键 | 行为 |
| --- | --- |
| ⌘0 | 返回概览 |
| ⌘1 / ⌘2 / ⌘3 / ⌘4 | 媒体 / 日历 / 笔记 / 文件架（已启用的工具） |
| ⌘N | 新建笔记并进入详情 |
| ⌘S | 保存当前笔记，保持编辑器打开 |
| Esc | 详情返回概览；概览收起 |
| Tab / Shift-Tab | 按系统键盘导航设置移动控件焦点 |

⌘Z 保留给文字编辑器的撤销；删除笔记用界面中的撤销按钮恢复。显式打开面板时允许键盘操作，悬停展开不主动抢走其他应用的键盘焦点。展开面板中的拖动交给内容控件，只有收起药丸支持拖动窗口。

应用设置或系统辅助功能中的“减少动态效果”任一开启时，停止装饰动画与文字滚动。长歌词仍可通过悬停提示读取全文。

### 展开耗时诊断

在菜单栏 XNook 菜单勾选“记录面板展开耗时”，再点击或双指下滑展开。诊断在本次运行期间生效，取消勾选或退出即结束。可以在“控制台”中按 `panel-expansion` 过滤，或用命令查看：

```sh
log stream --style compact --predicate 'subsystem == "com.meteorkid.xnook" AND category == "panel-expansion"'
```

同一组 `expansion` 的 `elapsedMS` 都从首次下滑位移或点击动作起算。`animationStart` 是提交动画的时间，开启减少动态效果时记录 `reducedMotionStart`。`firstFrame` 来自显示刷新时观测到的外壳呈现层变化，`contentReady` 是有效正文布局已被面板接受的时间。无法观测到的阶段会记录为不可用。验收下滑时用 `animationStart` 判断 37 毫秒上限，首帧和正文耗时单独对照。

## 验证

```sh
scratch=$(mktemp -d)
swift test --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
XNOOK_RENDER_UI=1 XNOOK_UI_EVIDENCE_DIR="$scratch/evidence" \
  swift test --scratch-path "$scratch" -Xswiftc -DXNOOK_DISABLE_PREVIEWS \
  --filter 'WorkflowPreviewTests|NotchWindowInteractionTests|PanelPluginNativeTests|PanelLayoutLibraryViewTests'
git diff --check
```

如果当前 XCTest 宿主无法创建文件访问书签，使用项目自带的临时签名宿主复测。脚本会在自己的临时目录编译并签名测试辅助应用。

```sh
./scripts/test-signed-bookmarks.sh --scratch-path "$scratch" \
  -Xswiftc -DXNOOK_DISABLE_PREVIEWS --filter GifResourceTests
```

工作流测试使用临时目录、独立 UserDefaults suite、假书签和事件。带 `XNOOK_RENDER_UI=1` 的验证需要 WindowServer。上述工作流截图在 `$scratch/evidence/workflow`，覆盖 800pt / 160pt 概览、笔记列表与编辑、日历详情和历史区域。生成双语六组件概览时另选 `PanelLayoutTemplatesPreviewTests/testBilingualSixModuleOverview`，输出目录为测试进程当前工作目录下的 `.build/layout-profiles-20261026/ui`。

人工检查重点：160pt 窄面板仍能滚动导航和内容；长标题不覆盖操作；笔记拖选与文件拖出不移动整个面板；开启减少动态效果后 GIF、果冻、磁吸和跑马灯停止；关联资料在结束任务和应用重启后仍可打开。

### 仅命令行工具的构建

Command Line Tools 不带 Xcode 的预览宏插件，可以显式关闭编译期预览声明；这不影响正式界面代码，也不永久修改工具链配置：

```sh
DEVELOPER_DIR=/Library/Developer/CommandLineTools \
  swift build --scratch-path "$(mktemp -d)" -Xswiftc -DXNOOK_DISABLE_PREVIEWS
```

Xcode 中的预览默认保持启用。完整 XCTest 验证仍需要含 XCTest 的 Xcode 工具链；如果 Xcode 提示许可尚未确认，请由使用者打开 Xcode 查看并完成初始化后再运行测试。

## 常见问题

- **历史文件打不开**：重新连接磁盘或恢复文件位置。旧记录没有独立书签时还需要文件架中的原引用。
- **日历空白**：区分未授权、未选择日历、当天没有日程以及当天全部已结束；按界面提示处理。
- **笔记只读**：原始存储未能安全读取。先重试，必要时使用保留原件副本的恢复入口，勿删除原文件进行测试。
- **快捷键没有响应**：先点击展开面板，使其获得键盘焦点；工具快捷键只选择已启用工具。
- **画面超出最大高度**：在内容区域滚动，或在设置中提高面板最大高度。

## 提交范围

相关 Sources、测试、CHANGELOG、README、设计说明和本指南，以及构建脚本的编译参数透传。不要包含用户原有 `.serena/project.yml` 改动和未跟踪的比赛、软著资料。提交前需用户确认。
