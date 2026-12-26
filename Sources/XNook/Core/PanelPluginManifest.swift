import Darwin
import Foundation

enum PanelSystemMetric: String, Codable, CaseIterable, Hashable, Sendable {
    case cpu, memory, battery, network

    var kind: PanelPluginKind {
        switch self {
        case .cpu: return .cpu
        case .memory: return .memory
        case .battery: return .battery
        case .network: return .network
        }
    }

    var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .battery: return "battery.75percent"
        case .network: return "arrow.up.arrow.down"
        }
    }

    var title: String { L10n.localized(zh: names.zh, en: names.en) }
    var names: (zh: String, en: String) {
        switch self {
        case .cpu: return ("CPU 占用", "CPU Usage")
        case .memory: return ("内存", "Memory")
        case .battery: return ("电池", "Battery")
        case .network: return ("网速", "Network Speed")
        }
    }

    var summaries: (zh: String, en: String) {
        switch self {
        case .cpu: return ("查看所有核心在采样间隔内的平均使用率。", "Average CPU usage across all cores since the last sample.")
        case .memory: return ("查看估算的已用物理内存与总内存，不含可回收缓存。", "Estimated physical memory in use and total memory, excluding reclaimable cache.")
        case .battery: return ("查看内置电池的剩余电量和充电状态。没有内置电池时显示不可用。", "Built-in battery level and charging state. Unavailable on Macs without a battery.")
        case .network: return ("查看活跃 Wi-Fi 和以太网接口的合计下载、上传速度。仅读取字节计数。", "Combined download and upload speeds for active Wi-Fi and Ethernet interfaces. Uses byte counters only.")
        }
    }
}

/// 卡片渲染类型。只决定由哪个内置 SwiftUI 渲染器绘制，不再充当作品的唯一标识。
/// 同一个类型可以有多个作者发布的不同作品，并同时安装。
enum PanelPluginKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case dualClock, countdown, cpu, memory, battery, network

    var systemMetric: PanelSystemMetric? { PanelSystemMetric(rawValue: rawValue) }

    var id: Self { self }

    var title: String {
        switch self {
        case .dualClock: return L10n.localized(zh: "双城时钟", en: "World Clock")
        case .countdown: return L10n.localized(zh: "项目倒计时", en: "Project Countdown")
        case .cpu, .memory, .battery, .network: return systemMetric?.title ?? rawValue
        }
    }

    var icon: String { systemMetric?.icon ?? (self == .dualClock ? "globe" : "hourglass") }
    var category: PanelPluginCategory {
        if systemMetric != nil { return .system }
        return self == .dualClock ? .time : .productivity
    }

    var requiredCapabilities: [PanelPluginCapability] {
        if systemMetric != nil { return [.systemStatus] }
        return self == .dualClock ? [.systemTime, .timeZones] : [.systemTime]
    }

    /// 作品可选的图标白名单，避免任意符号名导致空白卡片。
    var allowedIcons: [String] {
        switch self {
        case .dualClock:
            return ["globe", "clock", "globe.americas", "sun.max.fill", "moon.stars.fill", "arrow.left.arrow.right"]
        case .countdown:
            return ["hourglass", "flag.checkered", "calendar", "target", "timer", "alarm"]
        case .cpu, .memory, .battery, .network: return [icon]
        }
    }
}

enum PanelPluginCategory: String, Codable, CaseIterable, Identifiable {
    case time, productivity, system

    var id: Self { self }

    var title: String {
        switch self {
        case .time: return L10n.localized(zh: "时间与时区", en: "Time & Zones")
        case .productivity: return L10n.localized(zh: "项目与效率", en: "Projects")
        case .system: return L10n.localized(zh: "系统状态", en: "System")
        }
    }
}

/// 作品声明的宿主能力。只允许内置白名单，未知能力一律拒绝；将来新增能力必须随宿主升级。
enum PanelPluginCapability: String, Codable, CaseIterable, Hashable {
    case systemTime = "system-time"
    case timeZones = "time-zones"
    case systemStatus = "system-status"

    var title: String {
        switch self {
        case .systemTime: return L10n.localized(zh: "读取系统时间", en: "Read system time")
        case .timeZones: return L10n.localized(zh: "读取系统时区", en: "Read system zones")
        case .systemStatus: return L10n.localized(zh: "只读本机状态，不上传数据", en: "Read local metrics, no uploads")
        }
    }
}

/// 作品的稳定标识。格式与岛仔插件 ID 类似：至少两段用点分隔，每段小写字母开头，
/// 其余可用小写字母、数字和连字符，总长不超过 64。`xnook.` 前缀保留给内置作品。
struct PanelPluginWorkID: Hashable, Codable, RawRepresentable, Identifiable, CustomStringConvertible {
    let rawValue: String

    var id: String { rawValue }
    var description: String { rawValue }

    init?(rawValue: String) {
        guard Self.isValid(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    private init(unchecked: String) { rawValue = unchecked }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let id = Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid plug-in work ID")
        }
        self = id
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func isValid(_ raw: String) -> Bool {
        guard raw.utf8.count >= 3, raw.utf8.count <= 64 else { return false }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { part in
            guard let first = part.unicodeScalars.first, (97...122).contains(first.value) else { return false }
            return part.unicodeScalars.allSatisfy { scalar in
                (97...122).contains(scalar.value) || (48...57).contains(scalar.value) || scalar == "-"
            }
        }
    }

    static let builtinWorldClock = PanelPluginWorkID(unchecked: "xnook.world-clock")
    static let builtinCountdown = PanelPluginWorkID(unchecked: "xnook.countdown")

    static func builtin(_ kind: PanelPluginKind) -> Self {
        if let metric = kind.systemMetric { return Self(unchecked: "xnook.status." + metric.rawValue) }
        return kind == .dualClock ? .builtinWorldClock : .builtinCountdown
    }

    var isBuiltin: Bool { builtinKind != nil }
    var isReserved: Bool { rawValue.hasPrefix("xnook.") }

    var builtinKind: PanelPluginKind? {
        switch self {
        case .builtinWorldClock: return .dualClock
        case .builtinCountdown: return .countdown
        default: return PanelSystemMetric.allCases.first { Self.builtin($0.kind) == self }?.kind
        }
    }
}

/// 三段式版本号，用于作品版本、最低兼容宿主版本与更新/回退比较。
struct PanelPluginVersion: Hashable, Comparable, Codable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init?(string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.count <= 4,
                  part.unicodeScalars.allSatisfy({ (48...57).contains($0.value) }),
                  part.count == 1 || !part.hasPrefix("0"),
                  let value = Int(part) else { return nil }
            numbers.append(value)
        }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers[2]
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let version = Self(string: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid version")
        }
        self = version
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// 宿主版本来源：正式 .app 读取 Info.plist，其余场景（测试、命令行）使用当前源码版本。
enum PanelPluginHost {
    static let fallbackVersion = "1.6.8"

    static var currentVersion: PanelPluginVersion {
        let bundle = Bundle.main
        if bundle.bundleURL.pathExtension == "app",
           let raw = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           let version = PanelPluginVersion(string: raw) {
            return version
        }
        return PanelPluginVersion(string: fallbackVersion) ?? PanelPluginVersion(major: 1, minor: 6, patch: 8)
    }
}

enum PanelPluginOrigin: Codable, Equatable, Sendable {
    case builtin, sample, imported
    case community(String)

    var isCommunity: Bool {
        if case .community = self { return true }
        return false
    }

    // 继续使用 v2 的单字符串。社区发布者身份取自订阅公钥，不能由作品自报。
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        switch value {
        case "builtin": self = .builtin
        case "sample": self = .sample
        case "imported": self = .imported
        default:
            let key = String(value.dropFirst("community.".count))
            guard value.hasPrefix("community."), key.utf8.count == 64,
                  key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw PanelPluginFileError.invalidMetadata
            }
            self = .community(key)
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .builtin: try box.encode("builtin")
        case .sample: try box.encode("sample")
        case .imported: try box.encode("imported")
        case .community(let key): try box.encode("community." + key)
        }
    }

    var badge: String {
        switch self {
        case .builtin: return L10n.localized(zh: "官方内置", en: "Built-in")
        case .sample: return L10n.localized(zh: "示例", en: "Sample")
        case .imported: return L10n.localized(zh: "本地导入", en: "Imported")
        case .community: return L10n.localized(zh: "社区订阅", en: "Community")
        }
    }
}

/// 声明式作品的默认配置。安装时按当前时间换算成用户的本机配置，之后由用户自己修改。
struct PanelPluginDefaultConfiguration: Codable, Equatable {
    var first: String?
    var second: String?
    var title: String?
    var days: Int?

    static func dualClock(first: String, second: String) -> Self {
        Self(first: first, second: second, title: nil, days: nil)
    }

    static func countdown(title: String, days: Int) -> Self {
        Self(first: nil, second: nil, title: title, days: days)
    }

    func resolved(kind: PanelPluginKind, now: Date) -> PanelPluginConfiguration? {
        switch kind {
        case .dualClock:
            guard let first, let second else { return nil }
            return .dualClock(first: first, second: second)
        case .countdown:
            guard let title, let days else { return nil }
            let deadline = PanelPluginConfiguration.minute(now.addingTimeInterval(Double(days) * 86_400))
            return .countdown(title: title, deadline: deadline)
        case .cpu, .memory, .battery, .network:
            return kind.systemMetric.map { .systemStatus(metric: $0) }
        }
    }

    func summary(kind: PanelPluginKind) -> String {
        switch kind {
        case .dualClock:
            let a = first.flatMap(ClockCity.find)?.name ?? first ?? "—"
            let b = second.flatMap(ClockCity.find)?.name ?? second ?? "—"
            return a + " ↔ " + b
        case .countdown:
            let title = title ?? ""
            let count = days ?? 0
            return L10n.localized(zh: "\(title) · \(count) 天后", en: "\(title) · in \(count) days")
        case .cpu, .memory, .battery, .network:
            return L10n.localized(zh: "仅在显示时刷新", en: "While visible")
        }
    }

    func validate(kind: PanelPluginKind) throws {
        switch kind {
        case .dualClock:
            guard title == nil, days == nil, let first, let second,
                  first != second, ClockCity.find(first) != nil, ClockCity.find(second) != nil else {
                throw PanelPluginFileError.invalidConfiguration
            }
        case .countdown:
            guard first == nil, second == nil, let title, let days, (1...3650).contains(days) else {
                throw PanelPluginFileError.invalidConfiguration
            }
            let sample = PanelPluginConfiguration.countdown(
                title: title, deadline: Date(timeIntervalSince1970: 1_800_000_000))
            do { try sample.validate() } catch { throw PanelPluginFileError.invalidConfiguration }
        case .cpu, .memory, .battery, .network:
            guard first == nil, second == nil, title == nil, days == nil else {
                throw PanelPluginFileError.invalidConfiguration
            }
        }
    }
}

/// 声明式作品清单。只描述展示信息、渲染类型、默认值、能力声明与许可，
/// 不包含任何脚本、动态库或可执行内容。作者、简介等文字只作展示，不代表权限或官方认证。
struct PanelPluginManifest: Equatable, Codable {
    static let formatName = "xnook.plugin"
    static let formatVersion = 1
    static let maximumBytes = 16 * 1024

    var format = PanelPluginManifest.formatName
    var formatVersion = PanelPluginManifest.formatVersion
    var id: PanelPluginWorkID
    var name: String
    var nameEN: String?
    var version: PanelPluginVersion
    var author: String
    var summary: String
    var summaryEN: String?
    var icon: String
    var kind: PanelPluginKind
    var category: PanelPluginCategory
    var minimumHostVersion: PanelPluginVersion
    var capabilities: [PanelPluginCapability]
    var license: String?
    var defaultConfiguration: PanelPluginDefaultConfiguration

    var displayName: String { L10n.localized(zh: name, en: nameEN ?? name) }
    var displaySummary: String { L10n.localized(zh: summary, en: summaryEN ?? summary) }

    // 已缓存的官方清单在切换语言后也须保持一致。只在预览或创建时本地化默认项目名。
    private var localizedDefaults: PanelPluginDefaultConfiguration {
        var defaults = defaultConfiguration
        if id == .builtinCountdown { defaults.title = PanelPluginConfiguration.defaultProjectTitle }
        return defaults
    }

    var defaultSummary: String { localizedDefaults.summary(kind: kind) }

    func initialConfiguration(now: Date) -> PanelPluginConfiguration? {
        localizedDefaults.resolved(kind: kind, now: now)
    }

    func validate(allowReserved: Bool = false, checkHostVersion: Bool = true) throws {
        guard format == Self.formatName else { throw PanelPluginFileError.unsupportedFormat }
        guard formatVersion == Self.formatVersion else {
            throw PanelPluginFileError.unsupportedFormatVersion(formatVersion)
        }
        if !allowReserved, id.isReserved { throw PanelPluginFileError.reservedIdentifier }
        if kind.systemMetric != nil {
            guard allowReserved, id == .builtin(kind), category == .system, capabilities == [.systemStatus] else {
                throw PanelPluginFileError.unsupportedKind(kind.rawValue)
            }
        } else if category == .system || capabilities.contains(.systemStatus) {
            throw PanelPluginFileError.unsupportedCapability(PanelPluginCapability.systemStatus.rawValue)
        }

        func validText(_ text: String, limit: Int) -> Bool {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmed.isEmpty && text == trimmed && text.count <= limit
                && text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        }
        guard validText(name, limit: 40),
              nameEN.map({ validText($0, limit: 40) }) ?? true,
              validText(author, limit: 40),
              validText(summary, limit: 140),
              summaryEN.map({ validText($0, limit: 140) }) ?? true,
              kind.allowedIcons.contains(icon),
              license.map({ validText($0, limit: 40) }) ?? true else {
            throw PanelPluginFileError.invalidMetadata
        }
        var seen = Set<PanelPluginCapability>()
        for capability in capabilities {
            guard PanelPluginCapability.allCases.contains(capability), seen.insert(capability).inserted else {
                throw PanelPluginFileError.invalidMetadata
            }
        }
        for required in kind.requiredCapabilities where !seen.contains(required) {
            throw PanelPluginFileError.missingCapability(required.rawValue)
        }
        if checkHostVersion {
            guard minimumHostVersion <= PanelPluginHost.currentVersion else {
                throw PanelPluginFileError.hostTooOld(required: minimumHostVersion.description,
                                                      current: PanelPluginHost.currentVersion.description)
            }
        }
        try defaultConfiguration.validate(kind: kind)
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    private struct DTO: Codable {
        var format: String
        var formatVersion: Int
        var id: String
        var name: String
        var nameEN: String?
        var version: String
        var author: String
        var summary: String
        var summaryEN: String?
        var icon: String
        var kind: String
        var category: String
        var minimumHostVersion: String
        var capabilities: [String]
        var license: String?
        var defaultConfiguration: PanelPluginDefaultConfiguration?
    }

    private static let allowedKeys: Set<String> = [
        "format", "formatVersion", "id", "name", "nameEN", "version", "author", "summary", "summaryEN",
        "icon", "kind", "category", "minimumHostVersion", "capabilities", "license", "defaultConfiguration"
    ]

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw PanelPluginFileError.tooLarge }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PanelPluginFileError.unreadable
        }
        guard let format = object["format"] as? String else { throw PanelPluginFileError.unreadable }
        guard format == formatName else { throw PanelPluginFileError.unsupportedFormat }
        func strictInt(_ raw: Any?) -> Int? {
            guard let raw else { return nil }
            let ref = raw as AnyObject
            if CFGetTypeID(ref) == CFBooleanGetTypeID() { return nil }
            if let number = raw as? NSNumber, CFNumberIsFloatType(number) { return nil }
            return raw as? Int
        }
        guard let versionNumber = strictInt(object["formatVersion"]) else { throw PanelPluginFileError.unreadable }
        guard versionNumber == formatVersion else {
            throw PanelPluginFileError.unsupportedFormatVersion(versionNumber)
        }
        guard Set(object.keys).isSubset(of: allowedKeys) else { throw PanelPluginFileError.unreadable }
        guard let dto = try? JSONDecoder().decode(DTO.self, from: data) else {
            throw PanelPluginFileError.unreadable
        }
        guard let kind = PanelPluginKind(rawValue: dto.kind), kind.systemMetric == nil else {
            throw PanelPluginFileError.unsupportedKind(dto.kind)
        }
        guard let defaultObject = object["defaultConfiguration"] as? [String: Any] else {
            throw PanelPluginFileError.unreadable
        }
        let expectedDefaultKeys: Set<String> = kind == .dualClock ? ["first", "second"] : ["title", "days"]
        guard Set(defaultObject.keys) == expectedDefaultKeys else {
            throw PanelPluginFileError.invalidConfiguration
        }
        if kind == .countdown, strictInt(defaultObject["days"]) == nil {
            throw PanelPluginFileError.invalidConfiguration
        }
        var capabilities: [PanelPluginCapability] = []
        for raw in dto.capabilities {
            guard let capability = PanelPluginCapability(rawValue: raw) else {
                throw PanelPluginFileError.unsupportedCapability(raw)
            }
            capabilities.append(capability)
        }
        guard let id = PanelPluginWorkID(rawValue: dto.id) else { throw PanelPluginFileError.invalidIdentifier }
        if id.isReserved { throw PanelPluginFileError.reservedIdentifier }
        guard let version = PanelPluginVersion(string: dto.version) else { throw PanelPluginFileError.invalidVersion }
        guard let minimumHost = PanelPluginVersion(string: dto.minimumHostVersion) else {
            throw PanelPluginFileError.invalidVersion
        }
        guard let category = PanelPluginCategory(rawValue: dto.category) else {
            throw PanelPluginFileError.invalidMetadata
        }
        guard let defaults = dto.defaultConfiguration else { throw PanelPluginFileError.invalidConfiguration }
        let manifest = PanelPluginManifest(
            format: format, formatVersion: versionNumber, id: id, name: dto.name, nameEN: dto.nameEN,
            version: version, author: dto.author, summary: dto.summary, summaryEN: dto.summaryEN,
            icon: dto.icon, kind: kind, category: category, minimumHostVersion: minimumHost,
            capabilities: capabilities, license: dto.license, defaultConfiguration: defaults)
        try manifest.validate()
        return manifest
    }

    static func read(from url: URL) throws -> Self {
        guard url.isFileURL else { throw PanelPluginFileError.unreadable }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fd >= 0 else { throw PanelPluginFileError.unreadable }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw PanelPluginFileError.unreadable
        }
        guard info.st_size <= Int64(maximumBytes) else { throw PanelPluginFileError.tooLarge }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count <= maximumBytes {
            let remaining = maximumBytes + 1 - data.count
            let count = Darwin.read(fd, &buffer, min(buffer.count, remaining))
            if count > 0 {
                data.append(contentsOf: buffer[0..<count])
            } else if count == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                throw PanelPluginFileError.unreadable
            }
        }
        return try decode(data)
    }

    static func builtin(_ kind: PanelPluginKind) -> Self {
        switch kind {
        case .dualClock:
            return PanelPluginManifest(
                id: .builtinWorldClock, name: "双城时钟", nameEN: "World Clock",
                version: PanelPluginVersion(major: 1, minor: 0, patch: 0), author: "XNook",
                summary: "同时查看两地时间、日期和时差，自动跟随夏令时。",
                summaryEN: "Compare local dates and times with daylight saving adjustments.",
                icon: "globe", kind: .dualClock, category: .time,
                minimumHostVersion: PanelPluginVersion(major: 1, minor: 6, patch: 4),
                capabilities: [.systemTime, .timeZones], license: "Built-in",
                defaultConfiguration: .dualClock(first: "Asia/Shanghai", second: "America/New_York"))
        case .countdown:
            return PanelPluginManifest(
                id: .builtinCountdown, name: "项目倒计时", nameEN: "Project Countdown",
                version: PanelPluginVersion(major: 1, minor: 0, patch: 0), author: "XNook",
                summary: "设置项目名称与截止时间，按分钟查看剩余时间。",
                summaryEN: "Name a project and track time remaining to the minute.",
                icon: "hourglass", kind: .countdown, category: .productivity,
                minimumHostVersion: PanelPluginVersion(major: 1, minor: 6, patch: 4),
                capabilities: [.systemTime], license: "Built-in",
                defaultConfiguration: .countdown(title: "项目交付", days: 7))
        case .cpu: return status(.cpu)
        case .memory: return status(.memory)
        case .battery: return status(.battery)
        case .network: return status(.network)
        }
    }

    private static func status(_ metric: PanelSystemMetric) -> Self {
        Self(id: .builtin(metric.kind), name: metric.names.zh, nameEN: metric.names.en,
             version: PanelPluginVersion(major: 1, minor: 0, patch: 0), author: "XNook",
             summary: metric.summaries.zh, summaryEN: metric.summaries.en,
             icon: metric.icon, kind: metric.kind, category: .system,
             minimumHostVersion: PanelPluginVersion(major: 1, minor: 6, patch: 8), capabilities: [.systemStatus],
             license: "Built-in", defaultConfiguration: .init())
    }
}

enum PanelPluginFileError: LocalizedError, Equatable {
    case unreadable, tooLarge, unsupportedFormat, unsupportedFormatVersion(Int)
    case unsupportedKind(String), unsupportedCapability(String)
    case invalidIdentifier, reservedIdentifier, invalidVersion, invalidMetadata
    case hostTooOld(required: String, current: String), invalidConfiguration, missingCapability(String)
    case typeMismatch
    case versionConflict(existing: String, incoming: String)
    case alreadyInstalled, limitReached

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return L10n.localized(zh: "插件文件格式不正确，请选择 XNook 作品文件（.xnook-plugin.json）。",
                                  en: "Invalid plug-in file. Choose an XNook plug-in file (.xnook-plugin.json).")
        case .tooLarge:
            return L10n.localized(zh: "插件文件不能超过 16 KB。", en: "Plug-in files must be 16 KB or smaller.")
        case .unsupportedFormat:
            return L10n.localized(zh: "这不是 XNook 插件作品文件。", en: "This is not an XNook plug-in file.")
        case .unsupportedFormatVersion(let version):
            return L10n.localized(zh: "插件文件格式版本为 \(version)，需要更新版本的 X Nook。",
                                  en: "Plug-in format \(version) requires a newer version of X Nook.")
        case .unsupportedKind(let kind):
            return L10n.localized(zh: "不支持的作品类型「\(kind)」，需要更新版本的 X Nook。",
                                  en: "Unsupported plug-in type “\(kind)”. A newer X Nook is required.")
        case .unsupportedCapability(let capability):
            return L10n.localized(zh: "作品声明了未知能力「\(capability)」，需要更新版本的 X Nook。",
                                  en: "The plug-in requests an unknown capability “\(capability)”. A newer X Nook is required.")
        case .invalidIdentifier:
            return L10n.localized(zh: "作品 ID 需至少两段，用小写字母开头，只含小写字母、数字、连字符和点，最长 64 字符。",
                                  en: "A work ID needs at least two dot-separated parts starting with lowercase letters, using only lowercase letters, digits, hyphens and dots, up to 64 characters.")
        case .reservedIdentifier:
            return L10n.localized(zh: "「xnook.」开头的作品 ID 保留给内置作品，请换一个 ID。",
                                  en: "Work IDs starting with “xnook.” are reserved for built-in works.")
        case .invalidVersion:
            return L10n.localized(zh: "版本号需为三段式数字，例如 1.0.0。",
                                  en: "Use a three-part version such as 1.0.0.")
        case .invalidMetadata:
            return L10n.localized(zh: "请检查名称、作者、简介、图标、分类、能力声明和许可。名称与作者各 1–40 字，简介 1–140 字，不能换行。",
                                  en: "Check the name, author, summary, icon, category, capabilities and license. Name and author are 1–40 characters, summary 1–140 characters, without line breaks.")
        case .hostTooOld(let required, let current):
            return L10n.localized(zh: "此作品需要 X Nook \(required) 或更高版本，当前为 \(current)。",
                                  en: "This work requires X Nook \(required) or later. You have \(current).")
        case .invalidConfiguration:
            return L10n.localized(zh: "默认配置无效。双城时钟需提供两座不同城市；倒计时需提供 1–40 字名称和 1–3650 天期限。",
                                  en: "Invalid default configuration. A world clock needs two different cities; a countdown needs a 1–40 character name and 1–3650 days.")
        case .missingCapability(let capability):
            return L10n.localized(zh: "能力声明缺少「\(capability)」，请按模板补全。",
                                  en: "The capability declaration is missing “\(capability)”. Follow the template.")
        case .typeMismatch:
            return L10n.localized(zh: "同一作品 ID 不能更改卡片类型。", en: "A work ID cannot change its card type.")
        case .versionConflict(let existing, let incoming):
            return L10n.localized(zh: "已安装版本 \(existing)，此文件为 \(incoming)。同一版本不能覆盖为不同内容，也不能用旧版本覆盖新版本。",
                                  en: "Version \(existing) is installed and the file is \(incoming). The same version cannot be replaced with different content, and older versions cannot overwrite newer ones.")
        case .alreadyInstalled:
            return L10n.localized(zh: "该作品已安装，请使用更新流程或先移除。",
                                  en: "This work is already installed. Update it or remove it first.")
        case .limitReached:
            return L10n.localized(zh: "已安装作品数量已达上限，请先移除不需要的作品。",
                                  en: "The installed work limit has been reached. Remove a work first.")
        }
    }
}
