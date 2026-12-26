import SwiftUI

/// 分钟刷新只在卡片内部发生。隐藏、休眠和应用交接期间不保留定时器。
struct PluginTimeline<Content: View>: View {
    let active: Bool
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        if active {
            TimelineView(.everyMinute) { context in content(context.date) }
        } else {
            content(.now)
        }
    }
}

extension PanelPluginKind {
    var tint: Color {
        switch self {
        case .dualClock: return .teal
        case .countdown: return .orange
        case .cpu: return .blue
        case .memory: return .indigo
        case .battery: return .green
        case .network: return .cyan
        }
    }
}

struct PanelPluginFace: View {
    let configuration: PanelPluginConfiguration
    let now: Date
    var compact = false
    var workID: PanelPluginWorkID?
    var active = false

    var body: some View {
        Group {
            switch configuration {
            case .dualClock(let first, let second):
                if let a = ClockCity.find(first), let b = ClockCity.find(second) {
                    clocks(CityTime(a, at: now), CityTime(b, at: now))
                }
            case .countdown(let title, let deadline):
                countdown(title: title, deadline: deadline)
            case .systemStatus(let metric):
                LiveSystemStatus(metric: metric, active: active, compact: compact)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .expandedPanelDebugFrame(id: "pluginFace-" + (workID?.rawValue ?? configuration.kind.rawValue))
    }

    private func clocks(_ first: CityTime, _ second: CityTime) -> some View {
        HStack(spacing: compact ? 5 : 12) {
            city(first)
            if compact {
                Divider().frame(height: 32)
            } else {
                VStack(spacing: 4) {
                    Text(second.offsetDifference(from: first))
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "arrow.right").font(.system(size: 11))
                    Text(second.dayDifference(from: first)).font(.caption)
                }
                .fixedSize().foregroundStyle(.secondary)
            }
            city(second, trailing: true)
        }
    }

    private func city(_ time: CityTime, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: time.isDaytime ? "sun.max.fill" : "moon.stars.fill")
                    .foregroundStyle(time.isDaytime ? Color.orange : .teal).font(.system(size: 11))
                    .accessibilityHidden(true)
                Text(time.city.name).font(.system(size: 12, weight: .medium))
            }
            Text(time.time).font(.system(size: compact ? 20 : 24, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.65)
            Text(compact ? time.date : time.date + "  ·  " + time.utc)
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
        .help(time.city.name + "  " + time.date + "  " + time.time + "  " + time.utc)
    }

    private func countdown(title: String, deadline: Date) -> some View {
        let value = ProjectTimeRemaining(deadline: deadline, now: now)
        let target = deadline.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.pluginLocale))
        return HStack(spacing: 12) {
            if !compact {
                Image(systemName: value.expired ? "flag.checkered" : "hourglass")
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(.orange)
                    .frame(width: 42, height: 48)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title.isEmpty ? L10n.localized(zh: "未命名项目", en: "Untitled Project") : title)
                    .font(.system(size: 12, weight: .medium))
                Text(value.label)
                    .font(.system(size: compact ? 17 : 22, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.65)
                Text(target).font(.system(size: 10)).foregroundStyle(.secondary)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .help(title + "  ·  " + target)
    }
}

/// 概览插件条的统一排版规则：宽 540 点及以上两列，其余单列；奇数个时最后一卡通栏。
/// 预估高度、实际布局、滚动与测量签名都使用这里的同一份结果。
struct PanelPluginStripLayout: Equatable {
    let count: Int
    let width: CGFloat
    let columns: Int
    let rows: Int
    let cardWidth: CGFloat
    let fullWidthLastRow: Bool

    static let cardHeight: CGFloat = 84
    static let twoColumnThreshold: CGFloat = 540
    static let spacing: CGFloat = ExpandedPanelLayout.columnSpacing

    static func resolve(count: Int, width: CGFloat) -> PanelPluginStripLayout {
        let safeWidth = width.isFinite && width > 0 ? width : 0
        guard count > 0 else {
            return PanelPluginStripLayout(count: 0, width: safeWidth, columns: 0, rows: 0,
                                          cardWidth: 0, fullWidthLastRow: false)
        }
        let twoColumns = count >= 2 && safeWidth >= twoColumnThreshold
        let columns = twoColumns ? 2 : 1
        let rows = (count + columns - 1) / columns
        let cardWidth = twoColumns ? max(0, (safeWidth - spacing) / 2) : safeWidth
        return PanelPluginStripLayout(count: count, width: safeWidth, columns: columns, rows: rows,
                                      cardWidth: cardWidth, fullWidthLastRow: twoColumns && count % 2 == 1)
    }

    var height: CGFloat {
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * Self.cardHeight + CGFloat(rows - 1) * Self.spacing
    }

    func rowRanges() -> [Range<Int>] {
        guard rows > 0 else { return [] }
        return (0..<rows).map { row in
            let start = row * columns
            return start..<min(count, start + columns)
        }
    }

    func width(ofRow range: Range<Int>) -> CGFloat {
        if columns == 2 && range.count == 1 && fullWidthLastRow { return width }
        return cardWidth
    }
}

struct PanelPluginStrip: View {
    let items: [InstalledPanelPlugin]
    let width: CGFloat
    let active: Bool
    let open: (PanelPluginWorkID) -> Void
    @Environment(\.colorScheme) private var scheme

    static let cardHeight: CGFloat = PanelPluginStripLayout.cardHeight

    static func height(count: Int, width: CGFloat) -> CGFloat {
        PanelPluginStripLayout.resolve(count: count, width: width).height
    }

    var body: some View {
        let layout = PanelPluginStripLayout.resolve(count: items.count, width: width)
        let spacing = PanelPluginStripLayout.spacing
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(layout.rowRanges().enumerated()), id: \.offset) { _, row in
                let rowWidth = layout.width(ofRow: row)
                HStack(spacing: spacing) {
                    ForEach(Array(row), id: \.self) { index in
                        card(items[index], width: rowWidth)
                    }
                }
            }
        }
        .frame(width: layout.width, alignment: .leading)
        .expandedPanelDebugFrame(id: "pluginStrip")
        .accessibilityIdentifier("pluginStrip")
    }

    private func card(_ item: InstalledPanelPlugin, width cardWidth: CGFloat) -> some View {
        Button { open(item.id) } label: {
            PluginTimeline(active: active && item.kind.systemMetric == nil) { date in
                PanelPluginFace(configuration: item.configuration, now: date,
                                compact: cardWidth < 370, workID: item.id, active: active)
            }
            .padding(.horizontal, cardWidth < 200 ? 6 : 14)
            .frame(width: cardWidth, height: Self.cardHeight)
            .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.localized(zh: "查看「\(item.name)」详情", en: "Show details for \(item.name)"))
        .accessibilityIdentifier("pluginOverview-" + item.id.rawValue)
        .expandedPanelDebugFrame(id: "pluginOverview-" + item.id.rawValue)
    }
}

struct PinnedPluginLine: View {
    let entry: InstalledPanelPlugin
    let active: Bool

    private var configuration: PanelPluginConfiguration { entry.configuration }

    var body: some View {
        PluginTimeline(active: active && entry.kind.systemMetric == nil) { date in
            Group {
                switch configuration {
                case .systemStatus(let metric):
                    LiveSystemStatus(metric: metric, active: active, compact: true, pinned: true)
                case .dualClock(let first, let second):
                    if let a = ClockCity.find(first), let b = ClockCity.find(second) {
                        let first = CityTime(a, at: date)
                        let second = CityTime(b, at: date)
                        let title = first.city.name + " " + first.time + "  ·  " + second.city.name + " " + second.time
                        ViewThatFits(in: .horizontal) {
                            Text(title).fixedSize()
                            HStack(spacing: 6) {
                                time(first)
                                time(second)
                            }.fixedSize()
                            Text(first.time + " · " + second.time).minimumScaleFactor(0.7)
                        }
                        .help(title)
                        .accessibilityLabel(title)
                    }
                case .countdown(let title, let deadline):
                    let remaining = ProjectTimeRemaining(deadline: deadline, now: date)
                    ViewThatFits(in: .horizontal) {
                        Text(title + "  ·  " + remaining.label).fixedSize()
                        HStack(spacing: 5) {
                            Text(title).truncationMode(.tail)
                            Text(remaining.compactLabel).layoutPriority(1).minimumScaleFactor(0.7)
                        }
                    }
                    .help(title + "  ·  " + remaining.label)
                    .accessibilityLabel(title + "  ·  " + remaining.label)
                }
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("pluginPinned-" + entry.id.rawValue)
        .expandedPanelDebugFrame(id: "pluginPinned-" + entry.id.rawValue)
    }

    private func time(_ city: CityTime) -> some View {
        HStack(spacing: 3) {
            Image(systemName: city.isDaytime ? "sun.max.fill" : "moon.stars.fill").foregroundStyle(.secondary)
            Text(city.time).layoutPriority(1).minimumScaleFactor(0.8)
        }
    }
}
