import Foundation
import Observation

/// 用户的本机配置。布局文件不会读取这里的城市、项目名或到期时间。
enum PanelPluginConfiguration: Codable, Equatable {
    case dualClock(first: String, second: String)
    case countdown(title: String, deadline: Date)
    case systemStatus(metric: PanelSystemMetric)

    static var defaultProjectTitle: String { L10n.localized(zh: "项目交付", en: "Project launch") }

    var kind: PanelPluginKind {
        switch self {
        case .dualClock: return .dualClock
        case .countdown: return .countdown
        case .systemStatus(let metric): return metric.kind
        }
    }

    static func sample(_ kind: PanelPluginKind, now: Date) -> Self {
        switch kind {
        case .cpu: return .systemStatus(metric: .cpu)
        case .memory: return .systemStatus(metric: .memory)
        case .battery: return .systemStatus(metric: .battery)
        case .network: return .systemStatus(metric: .network)
        case .dualClock: return .dualClock(first: "Asia/Shanghai", second: "America/New_York")
        case .countdown:
            let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
            return .countdown(title: defaultProjectTitle, deadline: minute(nextWeek))
        }
    }

    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }

    func validate() throws {
        switch self {
        case .systemStatus: return
        case .dualClock(let first, let second):
            guard first != second else { throw PanelPluginError.sameCity }
            guard ClockCity.find(first) != nil, ClockCity.find(second) != nil else { throw PanelPluginError.invalidCity }
        case .countdown(let title, let deadline):
            guard !title.isEmpty, title.count <= 40, title.utf8.count <= 512,
                  title == title.trimmingCharacters(in: .whitespacesAndNewlines),
                  title.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else {
                throw PanelPluginError.invalidTitle
            }
            guard deadline.timeIntervalSince1970.isFinite, (0...253402300799).contains(deadline.timeIntervalSince1970),
                  Self.minute(deadline) == deadline else { throw PanelPluginError.invalidDate }
        }
    }
}

/// 已安装的作品：清单（名称/作者/版本/类型）+ 用户本机配置 + 显示位置与更新前快照。
struct InstalledPanelPlugin: Equatable, Codable, Identifiable {
    var manifest: PanelPluginManifest
    var configuration: PanelPluginConfiguration
    var enabled: Bool
    var inOverview: Bool
    var origin: PanelPluginOrigin
    var installedAt: Date?
    /// 上一次更新前的清单，用于回退。只保留一级。
    var rollbackManifest: PanelPluginManifest?
    /// 上一次更新前的来源标记；本地文件更新示例作品时用于回退恢复原徽章。
    var rollbackOrigin: PanelPluginOrigin?
    /// 只标记已校验的同源撤回，不改写用户的配置和概览偏好。
    var withdrawn: Bool?

    init(manifest: PanelPluginManifest, configuration: PanelPluginConfiguration,
         enabled: Bool = true, inOverview: Bool = false, origin: PanelPluginOrigin = .imported,
         installedAt: Date? = nil, rollbackManifest: PanelPluginManifest? = nil,
         rollbackOrigin: PanelPluginOrigin? = nil) {
        self.manifest = manifest
        self.configuration = configuration
        self.enabled = enabled
        self.inOverview = inOverview
        self.origin = origin
        self.installedAt = installedAt
        self.rollbackManifest = rollbackManifest
        self.rollbackOrigin = rollbackOrigin
        // 安装时预留撤回字段。撤回时 enabled 和 withdrawn 互换布尔值，满库也无需额外空间。
        if origin.isCommunity { self.withdrawn = false }
    }

    var id: PanelPluginWorkID { manifest.id }
    var kind: PanelPluginKind { manifest.kind }
    var version: PanelPluginVersion { manifest.version }
    var name: String { manifest.displayName }
    var canRollback: Bool { rollbackManifest != nil }

    /// 旧数据迁移与测试使用的内置作品。
    static func builtin(_ configuration: PanelPluginConfiguration, enabled: Bool = true,
                        inOverview: Bool = false) -> InstalledPanelPlugin {
        InstalledPanelPlugin(manifest: .builtin(configuration.kind), configuration: configuration,
                             enabled: enabled, inOverview: inOverview, origin: .builtin)
    }
}

struct PanelPluginLibrary: Equatable, Codable {
    static let currentVersion = 2
    static let maximumWorks = 60

    private(set) var version = PanelPluginLibrary.currentVersion
    private(set) var installed: [InstalledPanelPlugin] = []
    private(set) var pinnedID: PanelPluginWorkID?

    init() {}

    init(installed: [InstalledPanelPlugin], pinnedID: PanelPluginWorkID? = nil) {
        self.installed = installed
        self.pinnedID = pinnedID
    }

    func plugin(_ id: PanelPluginWorkID) -> InstalledPanelPlugin? {
        installed.first { $0.id == id }
    }

    func plugin(_ kind: PanelPluginKind) -> InstalledPanelPlugin? {
        plugin(.builtin(kind))
    }

    var pinned: InstalledPanelPlugin? {
        guard let pinnedID, let entry = plugin(pinnedID), entry.enabled else { return nil }
        return entry
    }

    var overview: [InstalledPanelPlugin] { installed.filter { $0.enabled && $0.inOverview } }

    /// 插件开关与作品数量可以改变概览高度，详情页和未添加插件的布局保留原测量标识。
    var overviewSignature: String {
        guard !installed.isEmpty else { return "" }
        let ids = overview.map { $0.id.rawValue + "@" + $0.version.description }
        return ids.isEmpty ? "" : "|plugins=" + ids.joined(separator: ",")
    }

    private static func validateManifest(_ manifest: PanelPluginManifest, origin: PanelPluginOrigin,
                                         checkHostVersion: Bool, throwing error: PanelPluginError) throws {
        if origin == .builtin {
            guard manifest.id.builtinKind == manifest.kind else { throw error }
        } else {
            guard !manifest.id.isReserved else { throw error }
        }
        do { try manifest.validate(allowReserved: origin == .builtin, checkHostVersion: checkHostVersion) } catch {
            throw error
        }
    }

    func validate() throws {
        guard version == Self.currentVersion, installed.count <= Self.maximumWorks,
              Set(installed.map(\.id)).count == installed.count,
              pinnedID == nil || pinned != nil else { throw PanelPluginError.unreadable }
        for entry in installed {
            if entry.withdrawn == true {
                guard case .community = entry.origin, !entry.enabled else { throw PanelPluginError.unreadable }
            }
            guard entry.configuration.kind == entry.manifest.kind else { throw PanelPluginError.unreadable }
            try Self.validateManifest(entry.manifest, origin: entry.origin,
                                      checkHostVersion: false, throwing: .unreadable)
            do { try entry.configuration.validate() } catch { throw PanelPluginError.unreadable }
            if let rollbackOrigin = entry.rollbackOrigin {
                guard entry.rollbackManifest != nil, entry.origin != .builtin, rollbackOrigin != .builtin else {
                    throw PanelPluginError.unreadable
                }
            }
            if let previous = entry.rollbackManifest {
                guard entry.origin != .builtin, previous.id == entry.id, previous.kind == entry.manifest.kind,
                      previous.version < entry.manifest.version else { throw PanelPluginError.unreadable }
                do { try previous.validate(checkHostVersion: false) } catch { throw PanelPluginError.unreadable }
            }
        }
    }

    enum Change {
        /// 兼容内置插件入口：按类型编辑或添加官方内置作品，不影响其他同类社区作品。
        case save(PanelPluginConfiguration, showNewInOverview: Bool = false)
        case edit(PanelPluginWorkID, PanelPluginConfiguration)
        case install(PanelPluginManifest, origin: PanelPluginOrigin)
        case update(PanelPluginManifest, origin: PanelPluginOrigin? = nil)
        case rollback(PanelPluginWorkID)
        case enable(PanelPluginWorkID, Bool)
        case overview(PanelPluginWorkID, Bool)
        case pin(PanelPluginWorkID, Bool)
        case remove(PanelPluginWorkID)
    }

    mutating func apply(_ change: Change, now: Date) throws {
        func index(_ id: PanelPluginWorkID) throws -> Int {
            guard let index = installed.firstIndex(where: { $0.id == id }) else { throw PanelPluginError.changed }
            return index
        }
        func validateDeadline(_ configuration: PanelPluginConfiguration) throws {
            if case .countdown(_, let deadline) = configuration, deadline <= now {
                throw PanelPluginError.pastDeadline
            }
        }
        switch change {
        case .save(let configuration, let showNewInOverview):
            try configuration.validate()
            try validateDeadline(configuration)
            let id = PanelPluginWorkID.builtin(configuration.kind)
            if let index = installed.firstIndex(where: { $0.id == id }) {
                installed[index].configuration = configuration
            } else {
                guard installed.count < Self.maximumWorks else { throw PanelPluginError.limitReached }
                installed.append(InstalledPanelPlugin(manifest: .builtin(configuration.kind),
                                                      configuration: configuration, inOverview: showNewInOverview,
                                                      origin: .builtin))
            }
        case .edit(let id, let configuration):
            let i = try index(id)
            guard configuration.kind == installed[i].kind else { throw PanelPluginError.typeMismatch }
            try configuration.validate()
            try validateDeadline(configuration)
            installed[i].configuration = configuration
        case .install(let manifest, let origin):
            try Self.validateManifest(manifest, origin: origin,
                                      checkHostVersion: true, throwing: .invalidManifest)
            if origin == .builtin && manifest != .builtin(manifest.kind) {
                throw PanelPluginError.invalidManifest
            }
            if let existing = installed.first(where: { $0.id == manifest.id }) {
                // 同一作品同版本且内容一致：幂等，不改动用户配置。
                if existing.manifest == manifest { return }
                if existing.version == manifest.version {
                    throw PanelPluginError.versionConflict(existing: existing.version.description,
                                                           incoming: manifest.version.description)
                }
                throw PanelPluginError.alreadyInstalled
            }
            guard installed.count < Self.maximumWorks else { throw PanelPluginError.limitReached }
            guard let configuration = manifest.initialConfiguration(now: now) else {
                throw PanelPluginError.invalidManifest
            }
            try configuration.validate()
            try validateDeadline(configuration)
            // 只有官方目录提供明确的「添加到概览」。外部文件和社区作品维持原来的确认与显示规则。
            installed.append(InstalledPanelPlugin(manifest: manifest, configuration: configuration,
                                                  inOverview: origin == .builtin, origin: origin, installedAt: now))
        case .update(let manifest, let incomingOrigin):
            do { try manifest.validate() } catch { throw PanelPluginError.invalidManifest }
            let i = try index(manifest.id)
            let existing = installed[i]
            guard existing.origin != .builtin else { throw PanelPluginError.invalidManifest }
            if let incomingOrigin, incomingOrigin == .builtin { throw PanelPluginError.invalidManifest }
            if case .community = incomingOrigin, incomingOrigin != existing.origin { throw PanelPluginError.changed }
            if existing.manifest == manifest { return }
            guard manifest.kind == existing.kind else { throw PanelPluginError.typeMismatch }
            guard manifest.version > existing.version else {
                throw PanelPluginError.versionConflict(existing: existing.version.description,
                                                       incoming: manifest.version.description)
            }
            // 本地配置保持不变；仅切换清单（及来源徽章）并记录一级回退快照。
            installed[i].rollbackManifest = existing.withdrawn == true ? nil : existing.manifest
            if let incomingOrigin, incomingOrigin != existing.origin {
                installed[i].rollbackOrigin = existing.withdrawn == true ? nil : existing.origin
                installed[i].origin = incomingOrigin
            } else {
                installed[i].rollbackOrigin = nil
            }
            installed[i].manifest = manifest
            installed[i].withdrawn = installed[i].origin.isCommunity ? false : nil
        case .rollback(let id):
            let i = try index(id)
            guard let previous = installed[i].rollbackManifest else { throw PanelPluginError.noRollback }
            installed[i].manifest = previous
            if let previousOrigin = installed[i].rollbackOrigin {
                installed[i].origin = previousOrigin
            }
            installed[i].withdrawn = installed[i].origin.isCommunity ? false : nil
            installed[i].rollbackManifest = nil
            installed[i].rollbackOrigin = nil
        case .enable(let id, let value):
            let i = try index(id)
            if value && installed[i].withdrawn == true { throw PanelPluginError.withdrawn }
            installed[i].enabled = value
            if !value && pinnedID == id { pinnedID = nil }
        case .overview(let id, let value):
            let i = try index(id)
            guard installed[i].enabled else { throw PanelPluginError.disabled }
            installed[i].inOverview = value
        case .pin(let id, let value):
            guard try installed[index(id)].enabled else { throw PanelPluginError.disabled }
            if value { pinnedID = id }
            else if pinnedID == id { pinnedID = nil }
        case .remove(let id):
            let i = try index(id)
            installed.remove(at: i)
            if pinnedID == id { pinnedID = nil }
        }
    }

    mutating func applyWithdrawals(_ policy: PluginCommunityCatalog.WithdrawalPolicy) {
        let origin = PanelPluginOrigin.community(policy.publisher)
        for i in installed.indices {
            let entry = installed[i]
            if entry.origin == origin && policy.releases.contains(.init(id: entry.id, version: entry.version)) {
                installed[i].enabled = false
                installed[i].withdrawn = true
                if pinnedID == entry.id { pinnedID = nil }
            }
            if let previous = entry.rollbackManifest, (entry.rollbackOrigin ?? entry.origin) == origin,
               policy.releases.contains(.init(id: entry.id, version: previous.version)) {
                installed[i].rollbackManifest = nil
                installed[i].rollbackOrigin = nil
            }
        }
    }
}

@Observable @MainActor
final class PanelPluginStore {
    /// 1.6.3 及以前的内置插件存储。
    static let legacyStorageKey = "nativePlugins.v1"
    /// 迁移前原值的只读备份，便于排查与回滚。
    static let legacyBackupKey = "nativePlugins.v1.backup"
    /// 插件作品库 v2：拆分渲染类型、作品 ID、版本、本机配置与回退快照。
    static let storageKey = "nativePlugins.v2"
    static let maximumBytes = 256 * 1024
    static let legacyMaximumBytes = 16 * 1024

    private let defaults: UserDefaults
    @ObservationIgnored private var lastRead: Data?
    @ObservationIgnored private var lastSubscription: Data?
    @ObservationIgnored private var needsWithdrawalSave = false
    @ObservationIgnored private var lastFailed: (key: String, data: Data?)?
    @ObservationIgnored private var isMigrating = false
    private(set) var library = PanelPluginLibrary()
    private(set) var loadError: PanelPluginError?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    private static func decodeLibrary(_ data: Data) -> PanelPluginLibrary? {
        guard let decoded = try? JSONDecoder().decode(PanelPluginLibrary.self, from: data),
              (try? decoded.validate()) != nil else { return nil }
        return decoded
    }

    func reload() {
        guard !isMigrating else { return }
        if let stored = defaults.object(forKey: Self.storageKey) {
            let subscription = defaults.data(forKey: PluginCommunityCatalog.WithdrawalPolicy.storageKey)
            if let data = stored as? Data {
                if data == lastRead, subscription == lastSubscription, loadError == nil { return }
                if let lastFailed, lastFailed.key == Self.storageKey, lastFailed.data == data, loadError != nil {
                    return
                }
            }
            guard let data = stored as? Data, data.count <= Self.maximumBytes else {
                fail(.unreadable, key: Self.storageKey, data: stored as? Data)
                return
            }
            if let header = try? JSONDecoder().decode(StoredHeader.self, from: data),
               header.version > PanelPluginLibrary.currentVersion {
                fail(.newerVersion, key: Self.storageKey, data: data)
                return
            }
            guard let decoded = Self.decodeLibrary(data) else {
                // 保留不可读的原值，不让失效的卡片继续常驻或被空库覆盖。
                fail(.unreadable, key: Self.storageKey, data: data)
                return
            }
            // 订阅和插件库分两次落盘。写第二项失败时，各窗口和重新启动后都先按撤回名单显示。
            var effective = decoded
            if let subscription, let policy = PluginCommunityCatalog.WithdrawalPolicy.read(subscription) {
                effective.applyWithdrawals(policy)
            }
            needsWithdrawalSave = effective != decoded
            lastSubscription = subscription
            lastRead = data
            library = effective
            lastFailed = nil
            loadError = nil
            return
        }
        if let legacy = defaults.object(forKey: Self.legacyStorageKey) {
            if let data = legacy as? Data, let lastFailed,
               lastFailed.key == Self.legacyStorageKey, lastFailed.data == data, loadError != nil {
                return
            }
            migrate(legacy)
            return
        }
        guard lastRead != nil || loadError != nil else { return }
        library = PanelPluginLibrary()
        lastRead = nil
        lastSubscription = nil
        needsWithdrawalSave = false
        lastFailed = nil
        loadError = nil
    }

    private func fail(_ error: PanelPluginError, key: String? = nil, data: Data? = nil) {
        lastRead = nil
        lastSubscription = nil
        needsWithdrawalSave = false
        lastFailed = key.map { (key: $0, data: data) }
        library = PanelPluginLibrary()
        loadError = error
    }

    private func migrate(_ stored: Any) {
        guard let data = stored as? Data, data.count <= Self.legacyMaximumBytes else {
            fail(.unreadable, key: Self.legacyStorageKey, data: stored as? Data)
            return
        }
        if let header = try? JSONDecoder().decode(StoredHeader.self, from: data), header.version > 1 {
            fail(.newerVersion, key: Self.legacyStorageKey, data: data)
            return
        }
        guard let legacy = try? JSONDecoder().decode(LegacyLibrary.self, from: data),
              let migrated = Self.migrate(legacy), (try? migrated.validate()) != nil else {
            fail(.unreadable, key: Self.legacyStorageKey, data: data)
            return
        }
        isMigrating = true
        defer { isMigrating = false }
        var writtenBytes: Data?
        do {
            let bytes = try JSONEncoder().encode(migrated)
            guard bytes.count <= Self.maximumBytes else {
                fail(.writeFailed, key: Self.legacyStorageKey, data: data)
                return
            }
            if defaults.object(forKey: Self.legacyBackupKey) == nil {
                defaults.set(data, forKey: Self.legacyBackupKey)
            }
            writtenBytes = bytes
            defaults.set(bytes, forKey: Self.storageKey)
            guard let confirm = defaults.data(forKey: Self.storageKey),
                  let decoded = Self.decodeLibrary(confirm), decoded == migrated else {
                if defaults.data(forKey: Self.storageKey) == writtenBytes {
                    defaults.removeObject(forKey: Self.storageKey)
                }
                fail(.writeFailed, key: Self.legacyStorageKey, data: data)
                return
            }
            // 确认 v2 可读后才移除 v1 原键，避免半迁移丢失旧设置。
            defaults.removeObject(forKey: Self.legacyStorageKey)
            library = migrated
            lastRead = bytes
            lastFailed = nil
            loadError = nil
        } catch {
            if let writtenBytes, defaults.data(forKey: Self.storageKey) == writtenBytes {
                defaults.removeObject(forKey: Self.storageKey)
            }
            fail(.writeFailed, key: Self.legacyStorageKey, data: data)
        }
    }

    private struct StoredHeader: Codable { var version: Int }

    private struct LegacyLibrary: Codable {
        struct Entry: Codable {
            var configuration: PanelPluginConfiguration
            var enabled: Bool
            var inOverview: Bool
        }
        var version: Int
        var installed: [Entry]
        var pinnedID: PanelPluginKind?
    }

    private static func migrate(_ legacy: LegacyLibrary) -> PanelPluginLibrary? {
        guard legacy.version == 1, legacy.installed.count <= 2 else { return nil }
        var entries: [InstalledPanelPlugin] = []
        for item in legacy.installed {
            let kind = item.configuration.kind
            guard kind.systemMetric == nil, !entries.contains(where: { $0.kind == kind }),
                  (try? item.configuration.validate()) != nil else {
                return nil
            }
            entries.append(InstalledPanelPlugin(manifest: .builtin(kind), configuration: item.configuration,
                                                enabled: item.enabled, inOverview: item.inOverview, origin: .builtin))
        }
        var pinned: PanelPluginWorkID?
        if let legacyPinned = legacy.pinnedID {
            let id = PanelPluginWorkID.builtin(legacyPinned)
            guard entries.contains(where: { $0.id == id && $0.enabled }) else { return nil }
            pinned = id
        }
        return PanelPluginLibrary(installed: entries, pinnedID: pinned)
    }

    func perform(_ change: PanelPluginLibrary.Change, expecting original: PanelPluginLibrary,
                 now: Date = .now) throws {
        reload()
        if let loadError { throw loadError }
        guard original == library else { throw PanelPluginError.changed }
        var next = library
        try next.apply(change, now: now)
        guard next != library else { return }
        try save(next)
    }

    func persistWithdrawals() throws {
        reload()
        if let loadError { throw loadError }
        if needsWithdrawalSave { try save(library) }
    }

    private func save(_ next: PanelPluginLibrary) throws {
        try next.validate()
        if next.installed.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            let bytes = try JSONEncoder().encode(next)
            guard bytes.count <= Self.maximumBytes else { throw PanelPluginError.storageLimitReached }
            defaults.set(bytes, forKey: Self.storageKey)
        }
        reload()
        guard library == next, loadError == nil, !needsWithdrawalSave else { throw PanelPluginError.writeFailed }
    }
}

enum IslandTickerContent: Equatable {
    case none, media
    case plugin(InstalledPanelPlugin)

    var isPlugin: Bool {
        if case .plugin = self { return true }
        return false
    }

    static func resolve(expanded: Bool, mediaTicker: Bool, activityVisible: Bool,
                        pinned: InstalledPanelPlugin?) -> Self {
        guard !expanded else { return .none }
        if mediaTicker { return .media }
        if !activityVisible, let pinned { return .plugin(pinned) }
        return .none
    }
}

enum PanelPluginError: LocalizedError, Equatable {
    case withdrawn
    case invalidTitle, invalidDate, pastDeadline, sameCity, invalidCity, disabled, changed
    case unreadable, newerVersion, writeFailed, limitReached, storageLimitReached
    case typeMismatch, invalidManifest, noRollback, alreadyInstalled
    case versionConflict(existing: String, incoming: String)

    var errorDescription: String? {
        switch self {
        case .withdrawn: return L10n.localized(zh: "该版本已撤回，请更新或移除。", en: "This version was withdrawn. Update or remove it.")
        case .invalidTitle: return L10n.localized(zh: "请填写 1–40 字的项目名，不要换行。", en: "Enter a project name of 1–40 characters without line breaks.")
        case .invalidDate: return L10n.localized(zh: "请检查截止时间。", en: "Check the deadline.")
        case .pastDeadline: return L10n.localized(zh: "请选择未来的截止时间。", en: "Choose a future deadline.")
        case .sameCity: return L10n.localized(zh: "请选择两座不同的城市。", en: "Choose two different cities.")
        case .invalidCity: return L10n.localized(zh: "此时区不可用，请重新选择。", en: "Choose an available time zone.")
        case .disabled: return L10n.localized(zh: "请先启用插件。", en: "Enable this plug-in first.")
        case .changed: return L10n.localized(zh: "插件已在其他窗口更改，请返回后重新查看。", en: "Plug-ins changed in another window. Go back and review them.")
        case .unreadable: return L10n.localized(zh: "无法读取插件配置，原数据已保留。", en: "Unable to read plug-in settings. The original data is preserved.")
        case .newerVersion: return L10n.localized(zh: "插件配置来自更新版本的 X Nook，原数据已保留。", en: "Plug-in settings are from a newer X Nook. The original data is preserved.")
        case .writeFailed: return L10n.localized(zh: "未能确认保存，请重新查看插件。", en: "Save could not be confirmed. Review the plug-in.")
        case .limitReached: return L10n.localized(zh: "已安装作品数量已达上限，请先移除不需要的作品。", en: "The installed work limit has been reached. Remove a work first.")
        case .storageLimitReached: return L10n.localized(zh: "已安装作品数据超过 256 KB 上限，请移除部分作品或精简信息后再试。", en: "Installed plug-in data exceeds the 256 KB limit. Remove a work or shorten its details and try again.")
        case .typeMismatch: return L10n.localized(zh: "配置与作品类型不匹配。", en: "The settings do not match this work’s card type.")
        case .invalidManifest: return L10n.localized(zh: "作品清单无效，无法保存。", en: "The plug-in manifest is invalid and cannot be saved.")
        case .noRollback: return L10n.localized(zh: "没有可回退的上一版本。", en: "There is no previous version to restore.")
        case .alreadyInstalled: return PanelPluginFileError.alreadyInstalled.localizedDescription
        case .versionConflict(let existing, let incoming):
            return PanelPluginFileError.versionConflict(existing: existing, incoming: incoming).localizedDescription
        }
    }
}
