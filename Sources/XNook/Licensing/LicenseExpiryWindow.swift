import AppKit
import SwiftUI

extension Notification.Name {
    /// 激活成功。用于让到期窗口自动关闭。
    static let xnookLicenseActivated = Notification.Name("xnookLicenseActivated")
    /// 请求打开设置窗口的授权页。
    static let xnookShowLicensePane = Notification.Name("xnookShowLicensePane")
    static let xnookLicenseLocked = Notification.Name("xnookLicenseLocked")
}

/// 首次设置或用户手动打开的独立授权窗口。
///
/// 为什么不是模态弹窗：模态弹窗会阻塞整个应用，用户在复制激活码时
/// 无法切换窗口。这里用普通窗口，用户可以从邮件里复制后粘回来。
final class LicenseExpiryWindowController {

    static let shared = LicenseExpiryWindowController()

    private var window: NSWindow?
    private var activationEntry: NSPanel?
    private var activationObserver: NSObjectProtocol?

    private init() {}

    func keepActivationEntry(on screen: NSScreen?, besideOtherIsland: Bool, action: @escaping () -> Void) {
        guard let screen = screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width = min(160, visible.width)
        let x = besideOtherIsland ? visible.minX + min(12, visible.width - width) : visible.midX - width / 2
        let frame = NSRect(x: x, y: visible.maxY - 38, width: width, height: 34)
        let panel = activationEntry ?? Self.makeActivationEntry(frame: frame, action: action)
        activationEntry = panel
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    static func makeActivationEntry(frame: NSRect, action: @escaping () -> Void) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        // 激活入口与正式小岛使用不同层级，避免联动将它识别为接管成功。
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]

        let entry = Button(action: action) {
            Label(L10n.localized(zh: "输入激活码", en: "Enter activation code"), systemImage: "lock.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("license-activation-entry")
        panel.contentView = NotchHostingView(rootView: entry)
        return panel
    }

    /// 显示激活窗口。重复调用只会把已有窗口前置。
    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = LicenseExpiryWindowView(onQuit: { NSApp.terminate(nil) })
        let hosting = NSHostingController(rootView: view)

        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.licenseExpiredWindowTitle
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        // 提高窗口层级，避免被其他应用遮挡
        window.level = .floating

        self.window = window

        // 激活成功后自动关闭窗口，无需用户手动关
        activationObserver = NotificationCenter.default.addObserver(
            forName: .xnookLicenseActivated,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.close()
            }
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        window?.orderOut(nil)
        window = nil
        activationEntry?.close()
        activationEntry = nil
    }
}

/// 独立授权窗口内容。
private struct LicenseExpiryWindowView: View {

    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.licenseExpiredWindowTitle)
                .font(.system(size: 17, weight: .semibold))

            LicenseActivationView(isCompact: true)

            Divider()

            Button(L10n.licenseQuit, action: onQuit)
                .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(width: 460)
    }
}
