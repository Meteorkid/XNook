import Observation
import SwiftUI

extension L10n {
    static var pluginMarket: String { localized(zh: "插件集市", en: "Plug-ins") }
    static var pluginLocale: Locale { Locale(identifier: isChinese ? "zh_CN" : "en_US") }
    static var pluginListSeparator: String { isChinese ? "、" : ", " }
}

@Observable @MainActor
final class PanelPluginDraft {
    let original: PanelPluginLibrary
    let manifest: PanelPluginManifest
    /// nil 表示从发现页新建官方内置作品；否则编辑已安装作品的本机设置。
    let workID: PanelPluginWorkID?
    var first = ""
    var second = ""
    var title = ""
    var deadline: Date

    init(manifest: PanelPluginManifest, workID: PanelPluginWorkID?, saved: PanelPluginConfiguration?,
         original: PanelPluginLibrary, now: Date) {
        self.original = original
        self.manifest = manifest
        self.workID = workID
        deadline = now
        let initial = saved ?? PanelPluginConfiguration.sample(manifest.kind, now: now)
        switch initial {
        case .systemStatus: break
        case .dualClock(let first, let second):
            self.first = first
            self.second = second
        case .countdown(let title, let deadline):
            self.title = saved == nil ? "" : title
            self.deadline = deadline
        }
    }

    var kind: PanelPluginKind { manifest.kind }
    var isNew: Bool { workID == nil }

    var configuration: PanelPluginConfiguration {
        switch kind {
        case .dualClock: return .dualClock(first: first, second: second)
        case .countdown:
            return .countdown(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                              deadline: PanelPluginConfiguration.minute(deadline))
        case .cpu, .memory, .battery, .network: return .sample(kind, now: deadline)
        }
    }

    func swapCities() { (first, second) = (second, first) }
}

struct PanelPluginEditor: View {
    @Bindable var draft: PanelPluginDraft
    let active: Bool
    let onCancel: () -> Void
    let onSave: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: draft.manifest.icon).foregroundStyle(draft.kind.tint)
                Text(draft.manifest.displayName).font(.headline).lineLimit(1)
                Spacer()
                Text(L10n.localized(zh: "实时预览", en: "Live preview")).foregroundStyle(.secondary)
            }
            .frame(height: 48)
            .padding(.horizontal, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PluginTimeline(active: active) { now in
                        PanelPluginFace(configuration: draft.configuration, now: now, workID: draft.workID)
                    }
                    .frame(height: 68)
                    .padding(16)
                    .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
                    if draft.kind == .dualClock { clockForm } else { countdownForm }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Text(L10n.localized(zh: "仅保存在此 Mac 上", en: "Stored on this Mac only"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.localized(zh: "取消", en: "Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("pluginCancel")
                Button(draft.isNew ? L10n.localized(zh: "添加插件", en: "Add Plug-in") : L10n.save, action: onSave)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("pluginSave")
            }
            .padding(16)
            .expandedPanelDebugFrame(id: "pluginEditorFooter")
        }
    }

    private var clockForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                ClockCityButton(title: L10n.localized(zh: "第一座城市", en: "First city"), selection: $draft.first)
                    .accessibilityIdentifier("clockFirst")
                Button { draft.swapCities() } label: {
                    Image(systemName: "arrow.left.arrow.right").frame(width: 24, height: 24)
                }
                .help(L10n.localized(zh: "交换两座城市", en: "Swap cities"))
                .accessibilityLabel(L10n.localized(zh: "交换两座城市", en: "Swap cities"))
                .accessibilityIdentifier("clockSwap")
                ClockCityButton(title: L10n.localized(zh: "第二座城市", en: "Second city"), selection: $draft.second)
                    .accessibilityIdentifier("clockSecond")
            }
            Text(L10n.localized(zh: "点击城市更换时区。中间的时差和日期以第一座城市为准。",
                                en: "Choose a city to change its time zone. The difference is relative to the first city."))
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            Text(L10n.localized(zh: "常用组合", en: "Popular pairs")).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                pair("Asia/Shanghai", "America/New_York")
                pair("Beijing", "Europe/London")
                pair("Asia/Tokyo", "America/Los_Angeles")
            }
        }
        .expandedPanelDebugFrame(id: "pluginClockForm")
    }

    private func pair(_ first: String, _ second: String) -> some View {
        let a = ClockCity.find(first)
        let b = ClockCity.find(second)
        return Group {
            if let a, let b {
                Button(a.name + " · " + b.name) {
                    draft.first = first
                    draft.second = second
                }
                .lineLimit(1)
            }
        }
    }

    private var countdownForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text(L10n.localized(zh: "项目名称", en: "Project"))
                    TextField(L10n.localized(zh: "例如，产品发布", en: "For example, product launch"), text: $draft.title)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("countdownTitle")
                }
                GridRow {
                    Text(L10n.localized(zh: "截止时间", en: "Due"))
                    DatePicker(L10n.localized(zh: "截止时间", en: "Due"), selection: $draft.deadline,
                               displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .environment(\.locale, L10n.pluginLocale)
                        .accessibilityIdentifier("countdownDeadline")
                }
            }
            HStack(spacing: 8) {
                ForEach([1, 7, 30], id: \.self) { days in
                    Button(L10n.localized(zh: "\(days) 天后", en: days == 1 ? "Tomorrow" : "In \(days) days")) {
                        if let target = Calendar.current.date(byAdding: .day, value: days, to: .now) {
                            draft.deadline = PanelPluginConfiguration.minute(target)
                        }
                    }
                }
            }
            Text(L10n.localized(zh: "按本机时间设置，精确到分钟。到期后保留项目，可随时改期。",
                                en: "Set a local deadline to the minute. The project stays available for rescheduling."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .expandedPanelDebugFrame(id: "pluginCountdownForm")
    }
}

struct ClockCityButton: View {
    let title: String
    @Binding var selection: String
    @State private var showing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Button { showing = true } label: {
                HStack {
                    Text(ClockCity.find(selection)?.name ?? selection).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
                .frame(maxWidth: .infinity, minHeight: 24)
            }
            .popover(isPresented: $showing) {
                ClockCityPicker(selection: selection) { city in
                    selection = city.id
                    showing = false
                }
            }
        }
    }
}

struct ClockCityPicker: View {
    let selection: String
    let select: (ClockCity) -> Void
    @State private var query = ""
    @State private var cities = ClockCity.choices()
    @FocusState private var focused: Bool

    var body: some View {
        let matches = cities.filter { $0.matches(query) }
        VStack(spacing: 8) {
            TextField(L10n.localized(zh: "搜索城市或时区", en: "Search cities or time zones"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .accessibilityIdentifier("pluginCitySearch")
            if matches.isEmpty {
                Text(L10n.localized(zh: "没有找到城市，可试试英文名称。", en: "No cities found. Try a time zone name."))
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(matches) { city in
                            Button { select(city) } label: {
                                HStack {
                                    Text(city.name).lineLimit(1)
                                    Spacer()
                                    Text(city.zone.identifier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    if selection == city.id { Image(systemName: "checkmark") }
                                }
                                .padding(.horizontal, 6).frame(height: 27)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pluginCity-" + city.id)
                        }
                    }
                }
                .id(query)
            }
        }
        .padding(12)
        .frame(width: 308, height: 300)
        .onAppear { focused = true }
    }
}
