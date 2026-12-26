# X Nook 社区插件目录

一个签名文件包含本次上架的全部作品和仍然有效的撤回记录。目录只携带声明式作品，打包、签名和验签均在本地完成。作品清单的字段和限制见 [插件制作指南](plugin-authoring.md)。

## 用临时密钥演练

在 macOS 14 或更高版本的仓库根目录用 zsh 执行。以下命令在独立临时目录中编译工具，使用仓库内两个示例和虚构的旧版撤回记录。它们不会上传文件，也不会使用正式签名密钥。

```zsh
scratch=$(mktemp -d "${TMPDIR%/}/xnook-catalog.XXXXXXXX")
tool="$scratch/catalog"
swiftc -swift-version 5 -module-cache-path "$scratch/cache" \
  scripts/build-plugin-catalog.swift \
  Sources/XNook/Core/{PluginCommunityCatalog,PanelPluginManifest,PanelPluginStore,PanelPluginTime}.swift \
  Sources/XNook/Localization/L10n.swift -o "$tool"

work=$(mktemp -d "$scratch/demo.XXXXXXXX")
cp docs/examples/project-delivery-countdown.xnook-plugin.json "$work/"
cp docs/examples/london-tokyo-clocks.xnook-plugin.json "$work/"
cat > "$work/index.json" <<'JSON'
{
  "revision": 7,
  "entries": [
    {
      "id": "sample.project-delivery-countdown",
      "file": "project-delivery-countdown.xnook-plugin.json",
      "publishedOn": "2026-12-01",
      "updatedOn": "2026-12-20"
    },
    {
      "id": "sample.london-tokyo-clocks",
      "file": "london-tokyo-clocks.xnook-plugin.json",
      "publishedOn": "2026-12-15",
      "updatedOn": "2026-12-15"
    }
  ],
  "revoked": [
    {"id": "sample.project-delivery-countdown", "version": "0.9.0", "reason": "请更新到修复版。"}
  ]
}
JSON

"$tool" build "$work/index.json" "$work/payload.json"
test_key=$("$tool" demo "$work/payload.json" "$work/test-catalog.json")
"$tool" verify "$work/test-catalog.json" "$test_key"
```

预期输出为“验签通过，修订号 7，上架 2 项，撤回 1 项。”每次执行 `demo` 都在内存中生成新的 Ed25519 密钥对，只向标准输出写入公钥。测试信封只供本地演练。输出路径已存在时，工具会停止以保留旧文件。

## 准备索引

`index.json` 供维护者本地打包使用。`file` 是与索引同目录的 `.xnook-plugin.json` 普通文件名。相对路径、子目录和符号链接均会被拒绝。每份清单最多 16 KiB，原始字节直接用于计算大小、摘要和 Base64。`build` 会核对索引和作品清单的 ID，并调用客户端解析器校验整份目录，包括宿主兼容性。

维护者在更新前还要对照历史发布记录。工具只接收本次索引，无法判断过往发布记录。客户端会为当前订阅独立保留每项作品的最近版本、类型、摘要、日期和撤回名单，合计最多 1 MiB。即使下架后重新上架或本机缓存遗失，这些校验也继续生效。手动取消订阅会清除相关记录。

- 每次发布提高 `revision`，同一修订号只对应一份内容。
- 同一作品沿用原 ID、卡片类型和 `publishedOn`。发布新版本时提高三段式版本号，更新 `updatedOn`。保留原样的作品也保留原更新日期。
- 下架时移除上架项。撤回特定版本时，加入对应的 `id`、`version` 和简明的 `reason`，保留以往撤回记录。可同时上架同一 ID 的修复版。

## 文件格式与校验

`build` 生成 UTF-8 JSON 正文 `payload.json`。`sign` 和 `demo` 将正文原始字节与其签名分别转成标准 Base64，组成单个 UTF-8 JSON 信封。字段均为必填项，每层仅接受表中所列字段。

| 层级 | 字段 | 规则 |
| --- | --- | --- |
| 信封 | `payload`、`signature` | Ed25519 签名覆盖 Base64 解码后的正文原始字节，公钥由调用方独立提供 |
| 正文 | `formatVersion`、`revision`、`entries`、`revoked` | 格式版本为整数 1，修订号为正整数，后两者为数组，可为空 |
| `entries[]` | `manifest`、`sha256`、`size`、`publishedOn`、`updatedOn` | 清单原文的 Base64、64 位十六进制 SHA-256、原文字节数、上架日与更新日。日期采用 `yyyy-MM-dd`，更新日不能早于上架日 |
| `revoked[]` | `id`、`version`、`reason` | 有效的非保留 ID 和三段式版本，原因限 1–140 字，无首尾空白、控制符或换行 |

每个 ID 只能上架一次。同一 ID 和版本只能撤回一次，且不能同时上架。正文和最终信封分别限制为 1 MiB，需为两次 Base64 编码预留空间。只要一项不合规，整份目录即被拒绝。应用对外部目录和缓存文件均先验签再解析。未订阅时，社区页仅展示随应用分发的示例。

## 正式签名和独立验签

从可信渠道取得 32 字节原始公钥的 Base64，保存在 `XNOOK_CATALOG_PUBLIC_KEY`。将离线签名环境中的 `XNOOK_CATALOG_SIGNING_KEY` 设为 32 字节原始 Ed25519 私钥的 Base64，由本地密钥管理工具注入。不要把私钥写入参数、索引、脚本、仓库或日志。

用已审核的真实索引重新执行 `build`，再运行以下命令。`work` 指向本次审核目录，`tool` 指向上面编译的可执行文件。

```zsh
"$tool" sign "$work/payload.json" "$work/catalog.json" "$XNOOK_CATALOG_PUBLIC_KEY"
"$tool" verify "$work/catalog.json" "$XNOOK_CATALOG_PUBLIC_KEY"
```

`sign` 会先核对私钥对应的公钥，校验正文，再签名并回验。`verify` 只需要公钥，可在没有私钥的独立环境中运行。工具不会发布文件。

若验签失败，先核对公钥来源和编码，确认签名后的正文未被重新排版或替换。若摘要不符，请按原始文件重新打包。若提示版本或日期无效，请检查正整数、三段式版本、日期补零以及闰日。
