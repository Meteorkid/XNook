import Foundation

struct ClockCity: Identifiable, Equatable {
    let id: String
    let zone: TimeZone
    let name: String
    let english: String

    // 常用城市置顶。别名共用系统时区规则，不把固定时差写入配置。
    private static let favorites: [(String, String)] = [
        ("Asia/Shanghai", "上海"), ("Beijing", "北京"), ("Asia/Hong_Kong", "香港"),
        ("Asia/Taipei", "台北"), ("Asia/Tokyo", "东京"), ("Asia/Seoul", "首尔"),
        ("Asia/Singapore", "新加坡"), ("Asia/Bangkok", "曼谷"), ("Asia/Kuala_Lumpur", "吉隆坡"),
        ("Asia/Kolkata", "加尔各答"), ("Asia/Kathmandu", "加德满都"), ("Asia/Dubai", "迪拜"),
        ("Europe/London", "伦敦"), ("Europe/Paris", "巴黎"), ("Europe/Berlin", "柏林"),
        ("Europe/Moscow", "莫斯科"), ("Europe/Zurich", "苏黎世"), ("Europe/Amsterdam", "阿姆斯特丹"),
        ("America/New_York", "纽约"), ("America/Chicago", "芝加哥"), ("America/Denver", "丹佛"),
        ("America/Los_Angeles", "洛杉矶"), ("San Francisco", "旧金山"), ("America/Toronto", "多伦多"),
        ("America/Vancouver", "温哥华"), ("America/Sao_Paulo", "圣保罗"),
        ("Australia/Sydney", "悉尼"), ("Australia/Melbourne", "墨尔本"), ("Pacific/Auckland", "奥克兰"),
        ("Pacific/Honolulu", "檀香山"), ("Africa/Cairo", "开罗"), ("Africa/Johannesburg", "约翰内斯堡"),
        ("UTC", "协调世界时")
    ]

    static func find(_ id: String) -> Self? {
        let identifier: String
        switch id {
        case "Beijing": identifier = "Asia/Shanghai"
        case "San Francisco": identifier = "America/Los_Angeles"
        default:
            guard id == "UTC" || (id.contains("/") && id.utf8.count <= 80) else { return nil }
            identifier = id
        }
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        let english = String(id.split(separator: "/").last ?? "").replacingOccurrences(of: "_", with: " ")
        let chinese = favorites.first { $0.0 == id }?.1
        return Self(id: id, zone: zone, name: L10n.localized(zh: chinese ?? english, en: english), english: english)
    }

    static func choices() -> [Self] {
        let first = favorites.map(\.0)
        let featured = Set(first)
        let others = TimeZone.knownTimeZoneIdentifiers.filter { !featured.contains($0) && !$0.hasPrefix("Etc/") }
        return (first + others).compactMap(find)
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || [name, english, zone.identifier].contains { $0.localizedCaseInsensitiveContains(term) }
    }
}

struct CityTime: Equatable {
    let city: ClockCity
    let time: String
    let date: String
    let offset: Int
    let localDay: Int
    let isDaytime: Bool

    init(_ city: ClockCity, at instant: Date) {
        self.city = city
        let local = Calendar(identifier: .gregorian).dateComponents(in: city.zone, from: instant)
        let hour = local.hour ?? 0
        time = String(format: "%02d:%02d", hour, local.minute ?? 0)
        date = String(format: "%02d/%02d", local.month ?? 1, local.day ?? 1)
        offset = city.zone.secondsFromGMT(for: instant)
        // 两座城市各自的本地日期序号。国际日期变更线两侧可能相差两天。
        localDay = Int(floor((instant.timeIntervalSince1970 + Double(offset)) / 86_400))
        isDaytime = (6..<18).contains(hour)
    }

    static func offsetLabel(_ seconds: Int) -> String {
        let minutes = abs(seconds) / 60
        let sign = seconds < 0 ? "−" : "+"
        let fraction = minutes % 60 == 0 ? "" : String(format: ":%02d", minutes % 60)
        return "\(sign)\(minutes / 60)\(fraction)"
    }

    var utc: String { offset == 0 ? "UTC" : "UTC" + Self.offsetLabel(offset) }

    func dayDifference(from first: CityTime) -> String {
        let days = localDay - first.localDay
        switch days {
        case 0: return L10n.localized(zh: "同日", en: "Same day")
        case 1: return L10n.localized(zh: "次日", en: "Next day")
        case -1: return L10n.localized(zh: "前一日", en: "Previous day")
        default: return L10n.localized(zh: "\(days > 0 ? "+" : "")\(days) 天", en: "\(days > 0 ? "+" : "")\(days) days")
        }
    }

    func offsetDifference(from first: CityTime) -> String {
        let delta = offset - first.offset
        if delta == 0 { return L10n.localized(zh: "无时差", en: "Same time") }
        let hours = abs(delta) / 3600, minutes = abs(delta) / 60 % 60
        let h = hours > 0 ? L10n.localized(zh: "\(hours) 小时", en: "\(hours)h") : ""
        let m = minutes > 0 ? L10n.localized(zh: "\(minutes) 分", en: "\(minutes)m") : ""
        let duration = [h, m].filter { !$0.isEmpty }.joined(separator: " ")
        return delta > 0 ? L10n.localized(zh: "快 \(duration)", en: "\(duration) ahead")
                         : L10n.localized(zh: "慢 \(duration)", en: "\(duration) behind")
    }
}

/// 倒计时按真实时长计算，夏令时间切换时一天仍按 24 小时折算。
struct ProjectTimeRemaining: Equatable {
    let days: Int
    let hours: Int
    let minutes: Int

    init(deadline: Date, now: Date) {
        let total = Int(ceil(max(0, deadline.timeIntervalSince(now)) / 60))
        days = total / 1_440
        hours = (total % 1_440) / 60
        minutes = total % 60
    }

    var expired: Bool { days == 0 && hours == 0 && minutes == 0 }

    var compactLabel: String {
        if expired { return label }
        let prefix = days > 0 ? L10n.localized(zh: "\(days)天 ", en: "\(days)d ") : ""
        return prefix + String(format: "%02d:%02d", hours, minutes)
    }

    var label: String {
        if expired { return L10n.localized(zh: "已到期", en: "Due") }
        var units: [String] = []
        if days > 0 { units.append(L10n.localized(zh: "\(days) 天", en: "\(days)d")) }
        if hours > 0 { units.append(L10n.localized(zh: "\(hours) 小时", en: "\(hours)h")) }
        if minutes > 0 { units.append(L10n.localized(zh: "\(minutes) 分钟", en: "\(minutes)m")) }
        return units.joined(separator: " ")
    }
}
