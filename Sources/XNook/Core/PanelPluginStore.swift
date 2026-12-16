import Foundation
import Observation

/// 插件独立于六组件布局。布局文件不会读取这里的城市、项目名或到期时间。
enum PanelPluginID: String, CaseIterable, Codable, Identifiable {
    case dualClock, countdown

    var id: Self { self }
    var title: String {
        switch self {
        case .dualClock: return L10n.localized(zh: "双城时钟", en: "World Clock")
        case .countdown: return L10n.localized(zh: "项目倒计时", en: "Project Countdown")
        }
    }
    var icon: String { self == .dualClock ? "globe" : "hourglass" }
}

enum PanelPluginConfiguration: Codable, Equatable {
    case dualClock(first: String, second: String)
    case countdown(title: String, deadline: Date)

    var id: PanelPluginID {
        switch self {
        case .dualClock: return .dualClock
        case .countdown: return .countdown
        }
    }

    static func sample(_ id: PanelPluginID, now: Date) -> Self {
        switch id {
        case .dualClock: return .dualClock(first: "Asia/Shanghai", second: "America/New_York")
        case .countdown:
            let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
            return .countdown(title: L10n.localized(zh: "项目交付", en: "Project launch"), deadline: minute(nextWeek))
        }
    }

    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }

    func validate() throws {
        switch self {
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

struct InstalledPanelPlugin: Equatable, Codable, Identifiable {
    var configuration: PanelPluginConfiguration
    var enabled = true
    var inOverview = false
    var id: PanelPluginID { configuration.id }
}

struct PanelPluginLibrary: Equatable, Codable {
    private(set) var version = 1
    private(set) var installed: [InstalledPanelPlugin] = []
    private(set) var pinnedID: PanelPluginID?

    func plugin(_ id: PanelPluginID) -> InstalledPanelPlugin? {
        installed.first { $0.id == id }
    }

    var pinned: PanelPluginConfiguration? {
        guard let pinnedID, let entry = plugin(pinnedID), entry.enabled else { return nil }
        return entry.configuration
    }

    var overview: [InstalledPanelPlugin] { installed.filter { $0.enabled && $0.inOverview } }

    /// 插件开关可以改变概览高度，详情页和未添加插件的布局保留原测量标识。
    var overviewSignature: String {
        guard !installed.isEmpty else { return "" }
        let ids = overview.map(\.id.rawValue)
        return ids.isEmpty ? "" : "|plugins=" + ids.joined(separator: ",")
    }

    func validate() throws {
        guard version == 1, installed.count <= PanelPluginID.allCases.count,
              Set(installed.map(\.id)).count == installed.count,
              pinnedID == nil || pinned != nil else { throw PanelPluginError.unreadable }
        for entry in installed { try entry.configuration.validate() }
    }

    enum Change {
        case save(PanelPluginConfiguration)
        case enable(PanelPluginID, Bool)
        case overview(PanelPluginID, Bool)
        case pin(PanelPluginID, Bool)
        case remove(PanelPluginID)
    }

    mutating func apply(_ change: Change, now: Date) throws {
        func index(_ id: PanelPluginID) throws -> Int {
            guard let index = installed.firstIndex(where: { $0.id == id }) else { throw PanelPluginError.changed }
            return index
        }
        switch change {
        case .save(let configuration):
            try configuration.validate()
            if case .countdown(_, let deadline) = configuration, deadline <= now {
                throw PanelPluginError.pastDeadline
            }
            if let index = installed.firstIndex(where: { $0.id == configuration.id }) {
                installed[index].configuration = configuration
            } else {
                installed.append(InstalledPanelPlugin(configuration: configuration))
            }
        case .enable(let id, let value):
            let i = try index(id)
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
}

@Observable @MainActor
final class PanelPluginStore {
    static let storageKey = "nativePlugins.v1"
    private static let maximumBytes = 16 * 1024
    private let defaults: UserDefaults
    @ObservationIgnored private var lastRead: Data?
    private(set) var library = PanelPluginLibrary()
    private(set) var loadError: PanelPluginError?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    func reload() {
        guard let stored = defaults.object(forKey: Self.storageKey) else {
            guard lastRead != nil || loadError != nil else { return }
            library = PanelPluginLibrary()
            lastRead = nil
            loadError = nil
            return
        }
        if let data = stored as? Data, data == lastRead, loadError == nil { return }
        guard let data = stored as? Data, data.count <= Self.maximumBytes,
              let decoded = try? JSONDecoder().decode(PanelPluginLibrary.self, from: data),
              (try? decoded.validate()) != nil else {
            // 保留不可读的原值，不让失效的卡片继续常驻或被空库覆盖。
            lastRead = nil
            library = PanelPluginLibrary()
            loadError = .unreadable
            return
        }
        library = decoded
        lastRead = data
        loadError = nil
    }

    func perform(_ change: PanelPluginLibrary.Change, expecting original: PanelPluginLibrary, now: Date = .now) throws {
        reload()
        if let loadError { throw loadError }
        guard original == library else { throw PanelPluginError.changed }
        var next = library
        try next.apply(change, now: now)
        try next.validate()
        guard next != library else { return }
        if next.installed.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            let bytes = try JSONEncoder().encode(next)
            guard bytes.count <= Self.maximumBytes else { throw PanelPluginError.invalidTitle }
            defaults.set(bytes, forKey: Self.storageKey)
        }
        reload()
        guard library == next, loadError == nil else { throw PanelPluginError.writeFailed }
    }
}

enum IslandTickerContent: Equatable {
    case none, media
    case plugin(PanelPluginConfiguration)

    var isPlugin: Bool {
        if case .plugin = self { return true }
        return false
    }

    static func resolve(expanded: Bool, mediaTicker: Bool, activityVisible: Bool,
                        pinned: PanelPluginConfiguration?) -> Self {
        guard !expanded else { return .none }
        if mediaTicker { return .media }
        if !activityVisible, let pinned { return .plugin(pinned) }
        return .none
    }
}

enum PanelPluginError: LocalizedError, Equatable {
    case invalidTitle, invalidDate, pastDeadline, sameCity, invalidCity, disabled, changed, unreadable, writeFailed
    var errorDescription: String? {
        switch self {
        case .invalidTitle: return L10n.localized(zh: "请填写 1–40 字的项目名，不要换行。", en: "Enter a project name of 1–40 characters without line breaks.")
        case .invalidDate: return L10n.localized(zh: "请检查截止时间。", en: "Check the deadline.")
        case .pastDeadline: return L10n.localized(zh: "请选择未来的截止时间。", en: "Choose a future deadline.")
        case .sameCity: return L10n.localized(zh: "请选择两座不同的城市。", en: "Choose two different cities.")
        case .invalidCity: return L10n.localized(zh: "此时区不可用，请重新选择。", en: "Choose an available time zone.")
        case .disabled: return L10n.localized(zh: "请先启用插件。", en: "Enable this plug-in first.")
        case .changed: return L10n.localized(zh: "插件已在其他窗口更改，请返回后重新查看。", en: "Plug-ins changed in another window. Go back and review them.")
        case .unreadable: return L10n.localized(zh: "无法读取插件配置，原数据已保留。", en: "Unable to read plug-in settings. The original data is preserved.")
        case .writeFailed: return L10n.localized(zh: "未能确认保存，请重新查看插件。", en: "Save could not be confirmed. Review the plug-in.")
        }
    }
}
