# XNook Windows 软件授权（服务端租约）

Windows 端在 0.5.1 对齐 macOS `MeteorLicenseCore` 的服务器租约模型，不再把旧 `XNK1` 离线邀请码作为放行依据。目标是和 mac 共用同一套网站订单、设备名额和撤销语义。

## 授权模型

- XNook 官方构建 ¥9.9 买断（永久授权）；每份付费授权最多绑定 3 台设备，由服务器原子分配名额，可在软件内解绑换机。到期后锁定功能但保留本地数据与激活入口。
- 首次试用和激活需要联网；服务器首次登记设备时计算完整 7 × 24 小时试用期，刷新不重置；客户端拒绝试用使用权超过签发时刻 7 天的租约。
- 永久授权仍需至少每 7 天联网核验一次；月/年授权同时受使用权截止时间限制。
- 租约最长 7 天，客户端离线时只能依靠已有、签名有效且未到期的租约。
- 授权状态由本机 Ed25519 公钥验签决定；客户端不信任 `session.json` 中的明文，也不能通过改本地文件延长授权。

## 协议

所有请求为 HTTPS JSON POST，路径以 `/api/software-licenses/` 开始，`productId` 固定为 `xnook`。

| 路径 | 请求字段 |
| --- | --- |
| `trial` | `productId`, `deviceId`, `deviceName` |
| `activate` | 上述字段和 `code` |
| `refresh` | `productId`, `deviceId`, `deviceName`, `deviceToken` |
| `deactivate` | `productId`, `deviceId`, `deviceName`, `deviceToken` |

`trial`、`activate`、`refresh` 成功返回 `{ "lease": "...", "deviceToken": "..." }`；`deactivate` 只要求 2xx，响应体可以为空。刷新返回 401、403、404、410 时立即保存阻止访问状态；网络错误和 5xx 不延长租约，只允许已有有效租约继续使用。

租约格式：`MSL1.<base64url UTF8 JSON>.<base64url Ed25519 signature>`。签名原文是 ASCII `MSL1.` 与未重新排序的 payload segment 连接。载荷字段为 `version`、`productId`、`deviceId`、`licenseId`、`kind`、`issuedAt`、`expiresAt`、`entitlementExpiresAt`。

客户端校验：版本 1、产品 `xnook`、设备哈希、签发/到期时间、最长 7 天、月/年/试用不得超过使用权期限、永久授权不得带使用权截止时间。旧 `XNK1` 开头激活码直接提示迁移，不发送到服务器。

## 设备身份

Windows 优先使用 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid` 的 SHA-256；取不到时在 `License/device.json` 保存随机 UUID 的 SHA-256，不能每次启动重新生成。原始硬件标识不离开机器。

设备名取 `COMPUTERNAME`，截断到 100 字符，只用于服务端展示。

## 本地状态

`License/session.json` 保存租约、设备令牌、最近观测时间和服务端撤销标记；不使用 DPAPI，因为它不提供能抵抗同用户进程的保密性，租约完整性仍由签名保证。应用目录是 Tauri 数据目录下的 `License/`。

首次读取失败时只允许重新读盘；写入失败时只重试保存内存中的撤销/解绑记录，禁止重新读取旧租约把服务端已释放的设备重新放行。租约验签成功但落盘失败时不会报告激活成功，也不会把新租约当作可用。

网络请求只允许无凭据 HTTPS，15 秒超时、64 KiB 响应/16 KiB 租约上限并拒绝所有重定向。

离线时间取本地时间、已保存的最近时间、当前进程单调时钟推算时间的最大值。时钟回拨不能恢复过期租约；误设未来时间后，只有签发时刻与本机时间相差不超过 5 分钟的新鲜已验签 HTTPS 响应能重建时间锚点。

启动先恢复有效离线租约，再联网刷新；没有凭据且未被服务端阻止时申请试用。前端每 30 秒检查有效期，精确截止时间另设单次定时器，每 6 小时刷新，窗口重新获得焦点时重验。到期、撤销或存储失败会替换主界面；后台媒体轮询、日历提醒、Claude 完成提示和全局快捷键动作停止，实时字幕停止。

## 构建

正式构建必须注入网站公钥：

```powershell
$env:SOFTWARE_LICENSE_PUBLIC_KEY = '<Base64 32-byte Ed25519 public key>'
./scripts/build-release.ps1
```

`SOFTWARE_LICENSE_API_BASE_URL` 可覆盖默认 `https://www.imagentx.top`；只允许无凭据 HTTPS。不要在没有公钥的构建上宣称商业授权；未配置公钥时只显示开发版提示，不锁用户。

公钥不是私钥。私钥只由网站服务持有，不能进入客户端、仓库、构建日志或安装包。

## 生产构建与验收

- 2026-12-01 的 0.5.1 生产包从 mac 1.5.0 DMG 的 `Info.plist` 提取生产公钥 `SoftwareLicensePublicKey`，SHA-256 指纹 `feea02bdbb70c8aad874eb326b3ba601f825a3ceaf039254aaa1091288ca424e`，API 为 `https://www.imagentx.top`。
- 已用本机设备标识申请真实 14 天试用，生产 API 返回 `MSL1` 租约并通过生产公钥验签；正式包隔离安装后显示“试用中 · 剩余 14 天”，`license_refresh` 成功续期；标记服务端撤销后重启，主界面被授权页替换并显示撤销原因。
- 安装包 4,449,504 字节，SHA-256 `0b37bdd5f08bb421c239990534b7c3b98bbff26770349975a973a27146558ebc`；安装文件版本为 0.5.1，0.5.0 → 0.5.1 覆盖升级和卸载清理均通过。
- CI secret `SOFTWARE_LICENSE_PUBLIC_KEY` 已配置同一生产公钥；后续手动发布工作流会校验该密钥并嵌入构建。

## 缺口

- 尚未用真实付费订单验收激活、续费、第四台设备拒绝、管理员解绑后换机、断网 7 天边界和休眠跨期；试用/刷新/撤销链路已经走通。
- 当前安装包是本地自签名，`UnknownError` 表示证书链不受信任；正式发布仍需购买 OV/EV 证书或接入 Azure Trusted Signing。
- 与 mac 的 Keychain 不同，Windows 使用普通文件；若未来要求同用户进程不可读，需要 DPAPI/凭据管理器，但这不会改变签名校验。
- 解绑需要服务器成功确认；离线时不会伪造成功。

## 验证

- `cargo test license::`：MSL1 签名/产品/设备隔离、篡改、7 天离线/7 天试用边界、试用天数、过期/撤销状态映射、存储读失败重载与写失败禁止回退、未配置公钥。
- 前端 171 项测试覆盖授权卡与画布主面板；原生 116 项测试覆盖现有服务回归。
