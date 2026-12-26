# XNook 插件作品格式与创作者指南

本指南沿用 X Nook 1.6.4 的作品格式（`format: "xnook.plugin"`，`formatVersion: 1`）。从 1.6.7 开始，可通过[签名社区目录](plugin-catalog-format.md)分发作品。

X Nook 的插件作品采用**声明式配置**，文件只描述展示信息、渲染类型、默认值和能力声明。模板创作、本地导入与社区订阅均只支持**双城时钟**和**项目倒计时**。作品无法执行脚本、加载动态库、运行命令或发起网络请求。

「发现」首屏的[六款官方插件](native-plugins.md#官方插件与示例)随应用离线分发。其中 CPU 占用、内存、电池和网速仅供主应用读取本机状态。外部作品不能使用 `cpu`、`memory`、`battery`、`network` 类型、`system` 分类或 `system-status` 能力，签名目录也遵循相同限制。

## 两种创建方式

1. **模板创作（推荐）**：在「插件集市」右上角点「创作…」，选择模板，填写作品信息并调整默认配置（倒计时支持 7/14/30/90 天快捷设置），上方实时预览会自动校验；点「导出作品文件…」进入导出前确认页，核对将写入文件的字段后保存为 `.xnook-plugin.json`。如需提供英文名称（`nameEN`）与英文简介（`summaryEN`），可在导出的 JSON 中补充后再导入验证。
2. **手写或基于示例修改**：参考仓库 `docs/examples/` 下的两个示例文件（与内置示例商店 `Sources/XNook/Resources/PluginGallery.json` 内容一致）：

   - `docs/examples/london-tokyo-clocks.xnook-plugin.json`
   - `docs/examples/project-delivery-countdown.xnook-plugin.json`

   手写后同样可以在插件集市点「导入…」走预览与安装流程。

## 文件结构

```json
{
  "format": "xnook.plugin",
  "formatVersion": 1,
  "id": "alice.london-tokyo-shift",
  "name": "伦敦东京交接时间",
  "nameEN": "London–Tokyo Shift",
  "version": "1.0.0",
  "author": "Alice",
  "summary": "在同一个卡片查看伦敦与东京的当地时间与跨日。",
  "summaryEN": "See London and Tokyo local time and day offset in one card.",
  "icon": "clock",
  "kind": "dualClock",
  "category": "time",
  "minimumHostVersion": "1.6.4",
  "capabilities": ["system-time", "time-zones"],
  "license": "CC BY 4.0",
  "defaultConfiguration": {
    "first": "Europe/London",
    "second": "Asia/Tokyo"
  }
}
```

文件必须是 UTF-8 JSON 对象，大小不超过 16 KB；不能出现表中未列出的顶层字段（严格键集校验），`defaultConfiguration` 也不能出现当前类型不需要的键。

### 字段说明

| 字段 | 必填 | 说明与校验规则 |
| --- | --- | --- |
| `format` | 是 | 固定为 `xnook.plugin`；其他值会被拒绝（不是 XNook 插件作品文件） |
| `formatVersion` | 是 | 固定为 `1`；更高版本会提示需要升级 X Nook |
| `id` | 是 | 作品稳定标识。至少两段用 `.` 分隔，每段以小写字母开头，只能包含小写字母、数字和 `-`。总长 3–64 字符。`xnook.` 前缀保留给内置作品，本地导入和社区作品均不能使用 |
| `name` | 是 | 中文/默认名称，1–40 字，不能有首尾空白或换行 |
| `nameEN` | 否 | 英文名称，规则同 `name`；未填时英文界面回退显示 `name` |
| `version` | 是 | 三段式数字 `主.次.修订`，如 `1.0.0`；每段 1–4 位数字，不能有前导零 |
| `author` | 是 | 作者名，1–40 字，仅作展示，不代表官方认证 |
| `summary` | 是 | 简介，1–140 字，不能换行 |
| `summaryEN` | 否 | 英文简介，规则同 `summary` |
| `icon` | 是 | SF Symbols 名称，必须在对应类型的白名单内（见下表） |
| `kind` | 是 | 渲染类型为 `dualClock` 或 `countdown` |
| `category` | 是 | 可选 `time`（时间与时区）或 `productivity`（项目与效率）。双城时钟模板使用前者，项目倒计时模板使用后者 |
| `minimumHostVersion` | 是 | 最低兼容宿主版本，三段式；高于当前 X Nook 版本时拒绝导入 |
| `capabilities` | 是 | 能力声明数组，只允许 `system-time`、`time-zones`，不能重复；缺少渲染类型必需能力会被拒绝 |
| `license` | 否 | 许可文本，1–40 字，如 `CC BY 4.0`、`MIT` |
| `defaultConfiguration` | 是 | 默认配置，用于预览和安装时生成初始值；必须与 `kind` 匹配 |

### 类型、图标与能力

| `kind` | 必需能力 | 允许的 `icon` | `defaultConfiguration` |
| --- | --- | --- | --- |
| `dualClock` | `system-time`、`time-zones` | `globe`、`clock`、`globe.americas`、`sun.max.fill`、`moon.stars.fill`、`arrow.left.arrow.right` | `first`、`second`：两个不同且可识别的时区（IANA 标识或内置城市别名，如 `Europe/London`、`Asia/Tokyo`、`Beijing`） |
| `countdown` | `system-time` | `hourglass`、`flag.checkered`、`calendar`、`target`、`timer`、`alarm` | `title`（1–40 字，规则同名称）、`days`（整数 1–3650） |

模板创作时会自动填写当前宿主版本作为 `minimumHostVersion`、对应的分类、图标白名单与必需能力；手动修改其他类型时需同步修改 `icon`、`category`、`capabilities` 和 `defaultConfiguration`。

### 默认配置与安装时换算

- `dualClock`：安装时直接使用 `first`/`second` 作为初始城市，之后用户可自行更换或交换。
- `countdown`：`days` 是**天数**而非固定日期；安装时按安装时刻的当前分钟 + `days` 天换算成用户的截止时间，之后由用户自己修改项目名和截止时间。因此作者不能写死某个日期，也不会把作者本机的时间写进作品。

## 本机配置、更新与回退

- 用户安装后，作品清单（名称、作者、版本、类型、来源等）与本机配置分开保存。本机配置（城市、项目名、截止时间、启用、概览、常驻）只属于安装者，不会写回作品文件，也不会在分享布局时导出。
- 更新同一 `id` 的作品时，请提高 `version`。用户可先预览版本、来源、名称、简介、默认配置、许可和能力声明的变化。确认后保留本机设置与显示位置，并把未撤回的上一版清单及来源记作回退快照。用本地文件更新随应用分发的示例时，来源会变成「本地导入」。
- 同一 `id` 不允许修改 `kind`；同一版本但内容不同会被拒绝，不能用旧版本覆盖新版本。
- 更新后若出现问题，可在详情页点「回退」恢复到上一版本（只保留一级回退），本机配置同样保留。
- 多个同类型作品可以同时安装、同时显示在概览中（最多 60 个作品），互不覆盖；移除某个作品只清除它自己的本机设置。

## 在插件集市分享

作者可直接分享导出的 `.xnook-plugin.json`。接收者在「插件集市」点「导入…」选择文件，或将文件拖入集市窗口，先核对预览。

1. 预览页展示名称、作者、版本、简介、默认配置效果、作品 ID、最低兼容版本与能力声明，并明确提示“预览不会写入面板；确认后保存，默认启用、概览与常驻关闭”。
2. 若已安装相同版本且内容一致，会提示已安装，不需要重复添加；若版本更新则进入更新预览。
3. 文件无效、格式版本过高、未知类型/能力、保留 ID、宿主版本过低、默认配置非法、文件过大等情况会在导入前直接报错，不修改已有数据。

若要维护可订阅的作品集，请按[社区目录格式与签名指南](plugin-catalog-format.md)打包原始作品文件。上架日期、更新日期和撤回记录写在目录里，作品文件无需增加字段。维护者负责审核作品、自行托管签名目录，并提供独立核对公钥的渠道。用户取消订阅后，已添加的作品和本机设置仍然保留，但不再接收该来源的更新与撤回信息。

### 官方目录与社区审核

官方目录未开放在线投稿或托管。应用包内的 [`OfficialPlugins.json`](../Sources/XNook/Resources/OfficialPlugins.json) 只负责内置作品的顺序、双语短说明和搜索关键词。主应用逐项对照内置登记表，作品 ID 必须完整、唯一且全部已登记。索引缺失或校验失败时使用内置登记表。

作者与简介只作展示，来源徽章由安装途径决定（官方内置 / 示例 / 本地导入 / 社区订阅）。验签通过只说明目录与所核对的发布者公钥相符、内容完整，作品不会因此获得官方审核标记或系统状态权限。同一作品 ID 若已从其他来源安装，订阅目录中的版本无法覆盖它。

## 安全边界

- 主应用只在用户订阅或手动刷新时通过 HTTPS 获取签名目录。作品仍离线运行，订阅不会给作品增加权限。
- 文件读取严格限制 16 KB；清单解码、默认配置、能力声明与版本逐项校验。
- 联网能力、未知类型、未知能力必须等宿主升级并扩展白名单后才可能支持，当前一律拒绝。

## 本地校验命令

```sh
swift test --jobs 3 -Xswiftc -DXNOOK_DISABLE_PREVIEWS --filter 'PanelPlugin'
```

涉及清单格式与导入的回归用例在 `Tests/XNookTests/PanelPluginTests.swift`，界面与几何验证在 `Tests/XNookTests/PanelPluginNativeTests.swift`（需加 `XNOOK_RENDER_UI=1`）。
