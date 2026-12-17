import SwiftUI
import MeteorLicenseCore

/// 授权面板内容。被两个地方复用：
/// 1. 设置窗口中的「授权」页
/// 2. 首次设置或用户主动打开的授权窗口
///
/// 抽成独立视图而非各写一份，避免两处状态展示不一致。
struct LicenseActivationView: View {

    /// 独立授权窗口使用较紧凑的布局。
    let isCompact: Bool

    @State private var license: LicenseManager
    @State private var input: String = ""
    @State private var message: String?
    @State private var isError = false
    @State private var isWorking = false
    @State private var showsRebinding = false
    @FocusState private var inputFocused: Bool

    @MainActor
    init(isCompact: Bool = false, license: LicenseManager? = nil) {
        self.isCompact = isCompact
        _license = State(initialValue: license ?? .shared)
    }

    var showsDirectActivationForm: Bool {
        license.offersDirectActivation || license.requiresDeviceRebinding
            || (isCompact && !license.state.allowsAccess && license.state != .unconfigured)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 16 : 20) {
            statusSection
            if showsDirectActivationForm {
                activationForm
            } else if license.offersDeviceRebinding {
                DisclosureGroup(L10n.localized(zh: "重新绑定此设备", en: "Link this device again"), isExpanded: $showsRebinding) {
                    activationForm.padding(.top, 8)
                }
            }
            if let message {
                messageBanner(message)
            } else if !license.isLicensed, !license.isRecoveringAuthorization || showsRebinding,
                      let error = license.lastError {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
            licenseActions
        }
        .onAppear {
            license.refresh()
            inputFocused = showsDirectActivationForm
        }
        .onChange(of: showsDirectActivationForm) { _, visible in
            if visible && isCompact { inputFocused = true }
        }
    }

    // MARK: - 状态区

    @ViewBuilder
    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.licenseStatus)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 10) {
                statusIndicator
                VStack(alignment: .leading, spacing: 3) {
                    Text(license.statusSummary)
                        .font(.system(size: isCompact ? 14 : 13, weight: .medium))
                    if let days = license.remainingTrialDays {
                        Text(L10n.licenseTrialHint)
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                        // 剩余天数进度条：让"还剩多少"可感知，而不只是一个数字
                        trialProgressBar(remaining: days)
                    }
                    if let expiry = license.expirySummary {
                        Text(expiry).font(.caption).foregroundStyle(.secondary)
                    }
                    if license.isRecoveringAuthorization {
                        Text(L10n.localized(zh: "联网后会自动重试。", en: "Verification retries automatically when online."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.quaternary.opacity(0.5), lineWidth: 0.5)
            )
        }
    }

    /// 状态指示点：已激活绿、试用黄、到期红、未配置灰
    private var statusIndicator: some View {
        Circle()
            .fill(statusColor)
            .frame(width: 8, height: 8)
            .padding(.top, 5)
    }

    private var statusColor: Color {
        switch license.state {
        case .active(let payload): return payload.kind == .trial ? .orange : .green
        case .expired:      return .red
        case .unconfigured: return .gray
        case .needsConnection: return .orange
        case .blocked: return .red
        }
    }

    /// 试用剩余进度条
    private func trialProgressBar(remaining: Int) -> some View {
        let fraction = max(0, min(1, Double(remaining) / Double(SoftwareLicenseLimits.trialDays)))
        return GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.15))
                Capsule()
                    .fill(fraction > 0.3 ? Color.orange : Color.red)
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 4)
        .padding(.top, 2)
    }

    // MARK: - 输入区

    private var activationForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.licenseEnterCode)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)

            TextEditor(text: $input)
                .accessibilityIdentifier("license-activation-code")
                .font(.system(size: 11, design: .monospaced))
                .frame(height: isCompact ? 76 : 64)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(.quaternary.opacity(0.6), lineWidth: 0.5)
                )
                .focused($inputFocused)
                .disabled(isWorking)

            Text(L10n.licensePasteHint)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    Task { await performActivation() }
                } label: {
                    HStack(spacing: 6) {
                        if isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                        }
                        Text(isWorking ? L10n.licenseActivating : L10n.licenseActivate)
                    }
                    .frame(minWidth: 80)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking || license.isWorking || trimmedInput.isEmpty)

                Button(L10n.licensePasteFromClipboard) {
                    if let clipboard = NSPasteboard.general.string(forType: .string) {
                        input = clipboard
                        message = nil
                    }
                }
                .buttonStyle(.bordered)
            }
            Text(L10n.licenseHowToGetBody)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 消息横幅

    private func messageBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(isError ? .red : .green)
            Text(text)
                .font(.system(size: 11))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill((isError ? Color.red : Color.green).opacity(0.08))
        )
    }

    // MARK: - 操作区

    private var licenseActions: some View {
        HStack(spacing: 12) {
            if license.shouldPresentInitialActivationWindow {
                Button(L10n.localized(zh: "开始试用", en: "Start trial")) { Task { await license.connect() } }
                    .disabled(license.isWorking || isWorking)
            }
            if license.offersDirectActivation {
                Link(L10n.licensePurchase, destination: LicenseManager.purchaseURL)
            } else if let accountURL = URL(string: "https://www.imagentx.top/\(L10n.effectiveLanguage)/account#software-licenses") {
                Link(L10n.localized(zh: "管理设备与激活码", en: "Manage devices and licenses"), destination: accountURL)
            }
            if license.isLicensed {
                Button(L10n.licenseDeactivate) {
                    Task {
                        let result = await license.deactivate()
                        if case .failure(let reason) = result {
                            message = reason
                            isError = true
                        } else {
                            message = L10n.licenseDeactivated
                            isError = false
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(license.isWorking)
            } else if !license.state.allowsAccess {
                Button(L10n.localized(zh: "导出本地数据", en: "Export local data")) { LicenseDataExport.run() }
            }
        }
        .font(.caption)
    }

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 激活动作

    private func performActivation() async {
        isWorking = true
        message = nil

        let outcome = await license.activate(input: trimmedInput)
        isWorking = false

        switch outcome {
        case .success:
            isError = false
            message = L10n.localized(zh: "激活成功，感谢支持。", en: "Activated. Thank you for your support.")
            input = ""
            // 通知外部（如到期锁屏窗口）可以关闭
            NotificationCenter.default.post(name: .xnookLicenseActivated, object: nil)

        case .failure(let reason):
            isError = true
            message = reason
        }
    }
}
