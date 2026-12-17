import Foundation

/// 授权相关文案。
///
/// 与项目既有约定一致：在 `L10n` 的扩展中按 `localized(zh:en:)` 提供双语。
extension L10n {

    // MARK: - 设置页

    static var license: String { localized(zh: "授权", en: "License") }
    static var licenseStatus: String { localized(zh: "当前状态", en: "Status") }
    static var licenseEnterCode: String { localized(zh: "激活码", en: "Activation code") }
    static var licenseActivate: String { localized(zh: "激活", en: "Activate") }
    static var licenseActivating: String { localized(zh: "正在激活…", en: "Activating…") }
    static var licensePasteFromClipboard: String { localized(zh: "从剪贴板粘贴", en: "Paste from Clipboard") }
    static var licenseDeactivate: String { localized(zh: "解除激活", en: "Deactivate") }
    static var licenseDeactivated: String {
        localized(zh: "本机已解绑，可在其他设备使用激活码。",
                  en: "This device is unlinked. Use the activation code on another device.")
    }

    static var licensePasteHint: String {
        localized(
            zh: "从官网账户中复制对应软件的激活码，粘贴到这里后激活。",
            en: "Copy the matching activation code from your website account, then paste it here."
        )
    }

    static var licenseTrialHint: String {
        localized(
            zh: "试用期内可使用全部功能。试用结束后需输入激活码才能继续使用。",
            en: "All features are available during the trial. After it ends, an activation code is required to continue."
        )
    }

    static var licenseSectionHowToGet: String {
        localized(zh: "如何获取激活码", en: "How to get an activation code")
    }

    static var licenseHowToGetBody: String {
        localized(
            zh: "官方构建 ¥9.9 买断。在软件内输入激活码即可激活；每份授权最多绑定 3 台设备，可解绑换机，离线有效期最长 7 天。试用 7 天，到期后本地数据保留、仍可导出并在此输入激活码。旧版 XNK1 离线激活码请联系管理员迁移。",
            en: "The official build is a ¥9.9 one-time purchase. Enter the activation code in the app; each license supports up to three devices (deactivate to move), with up to seven days offline. The trial lasts seven days; after it ends local data is kept, can be exported, and the activation entry stays available. Contact the administrator to migrate an old XNK1 offline activation code."
        )
    }

    // MARK: - 到期窗口

    static var licenseExpiredWindowTitle: String {
        localized(zh: "X Nook 软件授权", en: "X Nook License")
    }

    static var licenseQuit: String { localized(zh: "退出", en: "Quit") }

    static var licensePurchase: String { localized(zh: "前往购买", en: "Purchase") }
}
