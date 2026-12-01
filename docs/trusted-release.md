# Windows 可信发布（R1）

本文件记录 2026-12-01 R1「可信发布」在本机的可复现流程与已验证结果。R1 阶段只在本地生成产物。0.5.1 随后已推送到 GitHub `main`，并以 `windows-v0.5.1` Pre-release 发布；发布资产与校验记录见本文开头。

## XNook 0.5.1 生产包（2026-12-01）

- 生产公钥从 mac 1.5.0 DMG 的 `Info.plist` 提取，SHA-256 指纹 `feea02bdbb70c8aad874eb326b3ba601f825a3ceaf039254aaa1091288ca424e`；构建时注入，GitHub Actions secret `SOFTWARE_LICENSE_PUBLIC_KEY` 已配置同一公钥。
- 安装包 4,449,504 字节，SHA-256 `0B37BDD5F08BB421C239990534B7C3B98BBFF26770349975A973A27146558EBC`，`FileVersion/ProductVersion=0.5.1`，签名状态 `UnknownError`（本地自签名证书 `3825EEEB5E249B97B7BC171FBB1674BC67D52510`，证书链不受信任）。
- 用生产 API 申请真实 14 天试用，`MSL1` 租约通过生产公钥验签；隔离安装后显示“试用中 · 剩余 14 天”，`license_refresh` 成功续期到新的 7 天租约；将 `session.json` 标记为服务端撤销后重启，主界面被授权页替换并显示撤销原因。
- 0.5.0 → 0.5.1 覆盖安装返回 0，`xnook.exe` 版本为 0.5.1；卸载返回 0，隔离目录已清理。
- 发布资产包含安装包、npm/Cargo CycloneDX SBOM 与 `SHA256SUMS.txt`；SBOM 哈希在同一目录清单中。

## R1 本地记录

## 工具链

- Node 22 / npm：`npm sbom` 生成前端 CycloneDX。
- Rust：`cargo-cyclonedx 0.5.10` 生成后端 CycloneDX；`--license-strict` 的 10 条旧式许可证警告会保留为 named license。
- X Island：`.config/dotnet-tools.json` 固定 `microsoft.sbom.dotnettool 4.1.13`、`vpk 1.2.161`、`cyclonedx 6.3.2`；`dotnet tool restore` 即可复现。
- 安装器：XNook 使用 Tauri NSIS；X Island 使用 Velopack（`--runtime win-x64 --delta None --noPortable`）。
- 签名：本机没有 Windows SDK `signtool`，脚本使用 PowerShell `Set-AuthenticodeSignature`。正式发布仍需要购买 OV/EV 证书或接入 Azure Trusted Signing。

## 生成 SBOM

XNook：

```powershell
cd windows
.\scripts\generate-sbom.ps1
```

输出 `windows\artifacts\sbom\xnook-npm.cdx.json`、`xnook-rust.cdx.json`、`SHA256SUMS.txt`。`artifacts` 已加入 `.gitignore`。

X Island：

```powershell
dotnet tool restore
.\scripts\generate-sbom.ps1
```

输出 `artifacts\sbom\xisland-app.cdx.json`（2 个组件：`XIsland.Core`、`Velopack`）与 `xisland-bridge.cdx.json`（1 个组件）。测试项目依赖被排除，避免把测试 SDK 混入生产 SBOM。

## 本地测试签名

```powershell
# XNook
cd windows
.\scripts\sign-local.ps1

# X Island
.\scripts\sign-local.ps1
```

脚本会复用当前用户证书存储中对应 Subject 的证书；没有时创建自签名证书，并导出公钥到 `artifacts\signing`。`Get-AuthenticodeSignature` 的 `UnknownError` 表示证书链在不受信任的根证书处终止；这是本地测试签名的预期结果，**不是可发布的可信签名**。

正式签名需要的输入：

- PFX 文件（含私钥）或硬件令牌 / Azure Trusted Signing 账号；
- 证书 Subject 与时间戳服务；
- CI Secrets：`SIGNING_PFX_BASE64`、`SIGNING_PFX_PASSWORD`。未配置时，`.github/workflows/windows-release.yml` 会产出未签名测试件。

## 安装、升级、回滚验证

### XNook NSIS

### XNook 0.5.1（历史测试 fixture，已被生产包取代）

- 用本地测试公钥构建、本地自签名：4,449,416 字节，SHA-256 `7A8107F426800A8548E4FBA26A38D166BD078846E0C360355C6FEBFCCCE93618`，`FileVersion/ProductVersion=0.5.1`，签名状态 `UnknownError`。
- 安装到隔离目录 `D:\Temp\XNook-051`，有效测试租约页面显示 `licensed`、离线期限与解绑入口；将 `session.json` 标记为服务端撤销后，主界面被授权门禁替换并显示撤销原因。
- 该包只用于正式公钥到手前的 UI/门禁验证，禁止发布；生产包见本文开头的 0.5.1 生产包记录。

### XNook 0.5.0

- 版本升到 0.5.0 后重新构建、签名，安装包 4,385,744 字节，SHA-256 `5F96AE7F7B3C261DE5D7330290E24ABBA458C9DCAE071E844F8871C8BC418CEF`，签名状态仍为 `UnknownError`（本地自签名根证书不受信任）。
- 隔离安装返回 0，文件版本 0.5.0；首次启动在隔离数据目录生成 `license.json`，进程响应；`uninstall.exe /S` 返回 0。
- 0.4.5 的覆盖升级结果保留如下。

### XNook 0.4.5

- 0.4.4 安装到隔离目录 `D:\Temp\XNook-R1`，再用 0.4.5 覆盖安装；两次 `/S` 均返回 0，`xnook.exe` 的 `FileVersion` 从 0.4.4 变为 0.4.5。
- 启动已安装的 `xnook.exe`，进程保持响应；`uninstall.exe /S` 返回 0，目录与卸载项被移除。
- 当前 0.4.5 安装包：4,315,840 字节，SHA-256 `1CEEAEF0DB1214EFD82384F9A65DA50753CFCDAD1886831F51541E8EA46F95CC`，签名状态 `UnknownError`。
- 旧 0.4.3 → 0.4.4 的覆盖升级也单独验证过，说明版本间 NSIS 升级路径可复用。

### X Island Velopack

- 隔离安装 `XIsland-win-Setup.exe` 到 `D:\Temp\XIsland-R1`：安装成功，`XIsland.App.exe` 可启动（主窗口为岛式隐藏窗，进程响应）。
- 安装钩子 `--veloapp-install`、`--veloapp-updated`、`--veloapp-obsolete`、`--veloapp-uninstall` 均返回成功；应用已在 `Program.Main` 最前面调用 `VelopackApp.Build().Run()`。
- 用同一 payload 打出 `1.1.2` 测试 nupkg，`Update.exe apply --package ... --norestart` 将 `current\sq.version` 从 1.1.1 切到 1.1.2；再用 `1.1.1-full.nupkg` 回滚到 1.1.1，两个方向均成功。
- 1.1.2 正式包再跑一次真实升级：1.1.1 Setup 安装后应用 `XIsland-1.1.2-full.nupkg`，`current\sq.version` 与 `XIsland.App.exe` 的 `FileVersion` 均为 1.1.2，应用可启动。
- `Update.exe uninstall --silent` 完成钩子、快捷方式、卸载项与目录清理；测试安装后已恢复本机原有 1.0.0 绿色安装与卸载项。
- 当前 1.1.2 安装器：108,257,056 字节，SHA-256 `25429eba688f59498463630107e08bfa922048b53728b69765c4a2cb05115afa`，签名状态 `UnknownError`。

## 更新边界

- XNook：保留 GitHub Releases 检查；新增“下载并运行安装包”，下载前要求 GitHub asset `digest` 提供 SHA-256，下载后本地流式校验，再交给 ShellExecute 启动 NSIS。没有签名证书时不冒充自动静默安装。
- X Island：Velopack 安装目录（`current` 与同级 `Update.exe`）会禁用原有 zip 自更新，避免 zip 替换破坏 `current`；便携目录继续使用 SHA-256 校验的 zip 自更新。设置页在 Velopack 安装下显示安装器管理提示。
- 尚未完成：正式证书采购、时间戳、GitHub Release 托管、Velopack 静态 feed 的托管与自动更新 UI。

## 未决风险

- 自签名证书不受系统信任，SmartScreen 仍会提示；不能把 `UnknownError` 当成发布签名。
- 当前机器没有干净虚拟机；安装验证在隔离目录与真实用户配置下完成，未能完全排除用户配置、已有安装与后台进程的影响。
- Velopack 的 Setup 目前通过实际运行验证；没有在 CI 中自动执行安装/卸载，因为 Windows runner 的交互式桌面与 UAC 行为不稳定。
