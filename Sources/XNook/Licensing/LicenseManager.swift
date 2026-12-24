import AppKit
import Foundation
import Observation
import MeteorLicenseCore

/// 共享授权协议的界面适配器；凭据与设备令牌只保存在钥匙串。
@MainActor
@Observable
final class LicenseManager {
    static let shared = LicenseManager()
    static let purchaseURL = URL(string: "https://www.imagentx.top/zh/products/xnook")!

    private(set) var state: SoftwareLicenseState
    private(set) var lastError: String?
    private(set) var isWorking = false
    private(set) var isMigratingLegacyAuthorization = false
    var onAccessChange: ((Bool) -> Void)?
    var onDeviceRebindingRequired: (() -> Void)?
    @ObservationIgnored private var notifiedDeviceRebinding = false

    @ObservationIgnored private let session: SoftwareLicenseSession
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let uptime: () -> TimeInterval
    @ObservationIgnored private let workspaceNotifications: NotificationCenter
    @ObservationIgnored private var checkTimer: Timer?
    @ObservationIgnored private var deadlineTimer: Timer?
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var legacyMigrationTask: Task<Void, Never>?
    @ObservationIgnored private var requestTask: Task<ActivationOutcome, Never>?
    @ObservationIgnored private var requestGeneration = 0
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var lastConnectionAttempt: TimeInterval?

    init(session: SoftwareLicenseSession, clock: @escaping () -> Date = Date.init,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.session = session
        self.clock = clock
        self.uptime = uptime
        self.workspaceNotifications = workspaceNotifications
        self.state = session.state
        self.lastError = session.lastError
        session.onStateChange = { [weak self] state in self?.apply(state) }
    }

    private convenience init() {
        Self.migrateLegacyLicenseDirectoryIfNeeded()
        let store = FileLicenseStore(name: "session")
        let deviceStore = FileLicenseStore(name: "device")
        // 必须在构造会话之前判定：会话的 `init` 会调用 `checkAccess()` →
        // `persist()`，第一次运行就把一份空记录写进文件，之后再也看不出
        // 「文件原本不存在」，迁移会被自己的守卫挡掉。
        let needsLegacyMigration = (try? store.load() == nil) == true
        let deviceID = (try? LicenseDeviceIdentity.resolve(store: deviceStore)) ?? ""
        let origin = Bundle.main.object(forInfoDictionaryKey: "SoftwareLicenseAPIBaseURL") as? String
        let api = SoftwareLicenseAPI(baseURL: origin.flatMap { URL(string: $0) } ?? URL(string: "https://www.imagentx.top")!)
        self.init(session: SoftwareLicenseSession(
            productId: "xnook", deviceId: deviceID, deviceName: String((Host.current().localizedName ?? "Mac").prefix(100)),
            publicKeyBase64: Bundle.main.object(forInfoDictionaryKey: "SoftwareLicensePublicKey") as? String,
            api: api, store: store
        ))
        if needsLegacyMigration { migrateLegacyKeychainIfNeeded(into: store) }
    }

    /// 旧版把授权记录放在 `Application Support/X Nook/License`，而笔记、托盘、
    /// 试用锚点都在 `Application Support/XNook`。统一到后者，避免备份/支持排查
    /// 漏掉其中一半。迁移只复制、不删除：旧目录留着作为失败时的回退。
    private static func migrateLegacyLicenseDirectoryIfNeeded() {
        let files = FileManager.default
        guard let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let legacy = support.appendingPathComponent("X Nook/License", isDirectory: true)
        let destination = support.appendingPathComponent("XNook/License", isDirectory: true)
        guard files.fileExists(atPath: legacy.path) else { return }
        try? files.createDirectory(at: destination, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        for name in ["session.json", "device.json"] {
            let source = legacy.appendingPathComponent(name)
            let target = destination.appendingPathComponent(name)
            guard files.fileExists(atPath: source.path),
                  !files.fileExists(atPath: target.path) else { continue }
            do {
                try files.copyItem(at: source, to: target)
                try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            } catch {
                NSLog("[license] legacy directory migration failed for %@: %@", name, String(describing: error))
            }
        }
    }

    /// 旧版本把授权记录存在登录钥匙串里。第一次用文件存储时把旧条目搬过来，
    /// 免得已激活的设备被判成未授权。
    ///
    /// 读取放到后台线程并给足 45 秒：系统那张「输入登录钥匙串密码」的授权框
    /// 需要用户手动点一次「始终允许」，上限太短会在用户点下去之前就放弃；
    /// 而这段时间绝不能占着主线程。读到之后热重载会话，界面自行恢复。
    /// 失败则写一个标记，之后不再重试。搬迁成功后**不删除**旧条目：
    /// 删除同样要走 ACL 授权，会再弹一次框。
    private func migrateLegacyKeychainIfNeeded(into store: FileLicenseStore) {
        let marker = store.fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("keychain-migration-attempted")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        // 无论成败都留一个标记：迁移只值得做一次，之后永不再碰钥匙串。
        FileManager.default.createFile(atPath: marker.path, contents: Data())

        migrateLegacyRecord(into: store) {
            let legacy = KeychainLicenseStore(service: "com.meteorkid.xnook.software-license")
            guard let data = try? legacy.load(timeout: 45) else {
                NSLog("[license] legacy keychain unreadable; migration skipped")
                return nil
            }
            return data
        }
    }

    func migrateLegacyRecord(into store: any LicenseCredentialStore,
                             load: @escaping @Sendable () -> Data?) {
        guard legacyMigrationTask == nil else { return }
        isMigratingLegacyAuthorization = true
        legacyMigrationTask = Task { @MainActor [weak self] in
            let data = await Task.detached(priority: .utility, operation: load).value
            guard let self else { return }
            defer {
                legacyMigrationTask = nil
                isMigratingLegacyAuthorization = false
            }
            guard !Task.isCancelled, !isStopped, let data else { return }
            do {
                try store.save(data)
                session.reloadStoredRecord()
                apply(session.state)
                lastError = session.lastError
            } catch {
                NSLog("[license] legacy keychain migration failed: %@", String(describing: error))
            }
        }
    }

    var isLicensed: Bool {
        if case .active(let payload) = state { return payload.kind != .trial }
        return false
    }

    var isRecoveringAuthorization: Bool {
        !state.allowsAccess && state != .unconfigured
            && (isMigratingLegacyAuthorization || session.canRecoverAuthorizationAutomatically)
    }

    var requiresDeviceRebinding: Bool {
        !state.allowsAccess && state != .unconfigured && session.requiresDeviceRebinding
    }

    var shouldPresentInitialActivationWindow: Bool {
        state == .needsConnection && !session.hasStoredAuthorization && !isRecoveringAuthorization
    }

    var offersDirectActivation: Bool {
        if case .active(let payload) = state { return payload.kind == .trial }
        return shouldPresentInitialActivationWindow
    }

    var offersDeviceRebinding: Bool {
        // 暂时离线的设备继续在后台恢复。拒绝授权时才让用户主动展开重新绑定。
        guard !isMigratingLegacyAuthorization else { return false }
        if case .blocked = state { return session.hasStoredAuthorization || !isRecoveringAuthorization }
        return state == .expired && !isRecoveringAuthorization
    }

    var remainingTrialDays: Int? {
        guard case .active(let payload) = state, payload.kind == .trial,
              let end = payload.entitlementExpiresAt else { return nil }
        return max(0, Int(ceil((end - session.effectiveNow(now: clock()).timeIntervalSince1970) / 86_400)))
    }

    var statusSummary: String {
        if isRecoveringAuthorization {
            if isWorking || isMigratingLegacyAuthorization {
                return L10n.localized(zh: "正在自动核验设备授权…", en: "Verifying device authorization…")
            }
            return L10n.localized(zh: "等待自动核验设备授权", en: "Waiting to verify device authorization")
        }
        switch state {
        case .active(let payload):
            if payload.kind == .trial {
                let days = remainingTrialDays ?? 0
                return L10n.localized(zh: "试用中 · 剩余 \(days) 天", en: "Trial · \(days) \(days == 1 ? "day" : "days") remaining")
            }
            switch payload.kind {
            case .lifetime: return L10n.localized(zh: "已激活 · 永久", en: "Activated · Lifetime")
            case .monthly: return L10n.localized(zh: "已激活 · 限时授权", en: "Activated · Time-limited")
            case .annual: return L10n.localized(zh: "已激活 · 一年", en: "Activated · 1 year")
            case .trial: return L10n.localized(zh: "试用中", en: "Trial")
            }
        case .unconfigured: return L10n.localized(zh: "此版本尚未配置授权公钥", en: "This build has no license public key configured")
        case .needsConnection: return L10n.localized(zh: "请联网开始 \(SoftwareLicenseLimits.trialDays) 天试用，或输入激活码。", en: "Connect to start a \(SoftwareLicenseLimits.trialDays)-day trial, or enter an activation code.")
        case .expired: return L10n.localized(zh: "当前设备授权已到期", en: "Device authorization has expired")
        case .blocked(let reason): return reason
        }
    }

    var expirySummary: String? {
        guard case .active(let payload) = state else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L10n.effectiveLanguage)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let offline = formatter.string(from: payload.deadline)
        if let entitlementEnd = payload.entitlementExpiresAt {
            let entitlement = formatter.string(from: Date(timeIntervalSince1970: entitlementEnd))
            return L10n.localized(zh: "使用权至 \(entitlement)；离线有效至 \(offline)。", en: "Access until \(entitlement); offline access until \(offline).")
        }
        return nil
    }

    func refresh(now: Date? = nil) {
        guard !isStopped else { return }
        session.checkAccess(now: now ?? clock())
        apply(session.state)
        lastError = session.lastError
    }

    func startMonitoring(onInitialConnectionFinished: (() -> Void)? = nil) {
        guard checkTimer == nil else { return }
        isStopped = false
        refresh()
        let check = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkAccessAndRecoverIfNeeded() }
        }
        RunLoop.main.add(check, forMode: .common)
        checkTimer = check
        let renewal = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.connectAutomatically() }
        }
        RunLoop.main.add(renewal, forMode: .common)
        refreshTimer = renewal
        wakeObserver = workspaceNotifications.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
                await self?.connectAutomatically()
            }
        }
        Task { [weak self] in
            guard let self else { return }
            await connectAutomatically()
            guard checkTimer === check, !isWorking else { return }
            onInitialConnectionFinished?()
        }
    }

    func stopMonitoring() {
        isStopped = true
        requestGeneration &+= 1
        legacyMigrationTask?.cancel()
        requestTask?.cancel()
        requestTask = nil
        isWorking = false
        checkTimer?.invalidate(); checkTimer = nil
        refreshTimer?.invalidate(); refreshTimer = nil
        deadlineTimer?.invalidate(); deadlineTimer = nil
        if let wakeObserver { workspaceNotifications.removeObserver(wakeObserver) }
        wakeObserver = nil
    }

    func checkAccessAndRecoverIfNeeded() async {
        refresh()
        guard checkTimer != nil, isRecoveringAuthorization, !isWorking,
              lastConnectionAttempt.map({ uptime() - $0 >= 60 }) ?? true else { return }
        await connect()
    }

    private func connectAutomatically() async {
        guard !requiresDeviceRebinding else { return }
        await connect()
    }

    func connect() async {
        _ = await performRequest { [weak self, session] in
            guard let self else { return }
            lastConnectionAttempt = uptime()
            await session.start()
        }
    }

    func activate(input: String) async -> ActivationOutcome {
        await performRequest { [session] in try await session.activate(code: input) }
    }

    func deactivate() async -> ActivationOutcome {
        await performRequest { [session] in try await session.deactivate() }
    }

    private func performRequest(_ operation: @escaping @MainActor () async throws -> Void) async -> ActivationOutcome {
        guard !isStopped, !Task.isCancelled else { return .failure("授权操作已取消。") }
        guard !isWorking else { return .failure("正在处理授权请求，请稍后再试。") }
        isWorking = true
        requestGeneration &+= 1
        let generation = requestGeneration
        let migration = legacyMigrationTask
        let task = Task { @MainActor () -> ActivationOutcome in
            do {
                // 旧设备令牌恢复后再联网，避免用空记录抢先申请试用。
                await migration?.value
                try Task.checkCancellation()
                try await operation()
                try Task.checkCancellation()
                return .success
            } catch { return .failure(error.localizedDescription) }
        }
        requestTask = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: { task.cancel() }
        guard !isStopped, generation == requestGeneration else { return .failure("授权操作已取消。") }
        requestTask = nil
        isWorking = false
        refresh()
        // 先刷新状态再保留本次错误，避免预校验错误被 session 的空错误覆盖。
        if case .failure(let reason) = result { lastError = reason }
        return result
    }

    private func apply(_ newState: SoftwareLicenseState) {
        guard !isStopped else { return }
        let previouslyAllowed = state.allowsAccess
        state = newState
        if newState.allowsAccess != previouslyAllowed {
            onAccessChange?(newState.allowsAccess)
            if newState.allowsAccess {
                NotificationCenter.default.post(name: .xnookLicenseActivated, object: nil)
            }
        }
        // 过期和明确拒绝可能都无访问权。明确拒绝单独提醒一次。
        if !requiresDeviceRebinding {
            notifiedDeviceRebinding = false
        } else if !notifiedDeviceRebinding, let onDeviceRebindingRequired {
            notifiedDeviceRebinding = true
            onDeviceRebindingRequired()
        }
        scheduleDeadline()
    }

    private func scheduleDeadline() {
        deadlineTimer?.invalidate()
        guard let deadline = session.nextDeadline else { deadlineTimer = nil; return }
        let interval = max(0.01, deadline.timeIntervalSince(session.effectiveNow(now: clock())))
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        deadlineTimer = timer
    }
}

enum ActivationOutcome: Equatable {
    case success
    case failure(String)
}

private struct UnavailableLicenseStore: LicenseCredentialStore {
    func load() throws -> Data? { throw SoftwareLicenseError.storage(-1) }
    func save(_ data: Data) throws { throw SoftwareLicenseError.storage(-1) }
    func delete() throws { throw SoftwareLicenseError.storage(-1) }
}
