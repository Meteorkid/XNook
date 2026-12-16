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

extension PanelPluginID {
    var tint: Color { self == .dualClock ? .teal : .orange }
}

struct PanelPluginFace: View {
    let configuration: PanelPluginConfiguration
    let now: Date
    var compact = false

    var body: some View {
        Group {
            switch configuration {
            case .dualClock(let first, let second):
                if let a = ClockCity.find(first), let b = ClockCity.find(second) {
                    clocks(CityTime(a, at: now), CityTime(b, at: now))
                }
            case .countdown(let title, let deadline):
                countdown(title: title, deadline: deadline)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .expandedPanelDebugFrame(id: "pluginFace-" + configuration.id.rawValue)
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

struct PanelPluginStrip: View {
    let items: [InstalledPanelPlugin]
    let width: CGFloat
    let active: Bool
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme

    static let cardHeight: CGFloat = 84

    static func height(count: Int, width: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        let rows = width >= 540 ? 1 : count
        return CGFloat(rows) * cardHeight + CGFloat(rows - 1) * ExpandedPanelLayout.columnSpacing
    }

    var body: some View {
        let spacing = ExpandedPanelLayout.columnSpacing
        let horizontal = items.count == 2 && width >= 540
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
        layout {
            ForEach(items) { item in
                let cardWidth = horizontal ? (width - spacing) / 2 : width
                Button(action: open) {
                    PluginTimeline(active: active) { date in
                        PanelPluginFace(configuration: item.configuration, now: date, compact: cardWidth < 370)
                    }
                    .padding(.horizontal, cardWidth < 200 ? 6 : 14)
                    .frame(width: cardWidth, height: Self.cardHeight)
                    .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.localized(zh: "打开插件集市", en: "Open Plug-ins"))
                .accessibilityIdentifier("pluginOverview-" + item.id.rawValue)
                .expandedPanelDebugFrame(id: "pluginOverview-" + item.id.rawValue)
            }
        }
    }
}

struct PinnedPluginLine: View {
    let configuration: PanelPluginConfiguration
    let active: Bool

    var body: some View {
        PluginTimeline(active: active) { date in
            Group {
                switch configuration {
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
        .accessibilityIdentifier("pluginPinned-" + configuration.id.rawValue)
        .expandedPanelDebugFrame(id: "pluginPinned-" + configuration.id.rawValue)
    }

    private func time(_ city: CityTime) -> some View {
        HStack(spacing: 3) {
            Image(systemName: city.isDaytime ? "sun.max.fill" : "moon.stars.fill").foregroundStyle(.secondary)
            Text(city.time).layoutPriority(1).minimumScaleFactor(0.8)
        }
    }
}
