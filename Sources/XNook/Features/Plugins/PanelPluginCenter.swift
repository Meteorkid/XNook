import AppKit
import Observation
import SwiftUI

@Observable @MainActor
final class PanelPluginSession {
    struct Confirmation {
        let original: PanelPluginLibrary
        let action: PanelPluginLibrary.Change
        let title: String
        let explanation: String
        let button: String
    }

    var onlyInstalled = false
    var draft: PanelPluginDraft?
    var confirmation: Confirmation?
    var errorMessage: String?

    func edit(_ id: PanelPluginID, library: PanelPluginLibrary, now: Date = .now) {
        errorMessage = nil
        draft = PanelPluginDraft(id: id, original: library, now: now)
    }

    func save(to store: PanelPluginStore, now: Date = .now) {
        guard let draft else { return }
        if perform(.save(draft.configuration), in: store, expecting: draft.original, now: now) {
            self.draft = nil
        }
    }

    func request(_ action: PanelPluginLibrary.Change, in store: PanelPluginStore, expecting original: PanelPluginLibrary) {
        errorMessage = nil
        switch action {
        case .remove(let id):
            confirmation = Confirmation(original: original, action: action,
                title: L10n.localized(zh: "移除「\(id.title)」？", en: "Remove \(id.title)?"),
                explanation: L10n.localized(zh: "此插件的本地设置将被清除。若想保留设置，可以先停用。",
                                             en: "This clears the plug-in’s local settings. Disable it to keep them."),
                button: L10n.localized(zh: "移除", en: "Remove"))
        case .pin(let next, true) where original.pinnedID != nil && original.pinnedID != next:
            guard let current = original.pinnedID else { return }
            confirmation = Confirmation(original: original, action: action,
                title: L10n.localized(zh: "将「\(next.title)」设为常驻？", en: "Pin \(next.title)?"),
                explanation: L10n.localized(zh: "小岛只常驻一个插件。「\(current.title)」将取消常驻，仍可继续使用。",
                                             en: "Only one plug-in can be pinned. \(current.title) will stay enabled."),
                button: L10n.localized(zh: "替换常驻", en: "Replace Pin"))
        default:
            perform(action, in: store, expecting: original)
        }
    }

    func confirm(_ pending: Confirmation, in store: PanelPluginStore) {
        confirmation = nil
        perform(pending.action, in: store, expecting: pending.original)
    }

    @discardableResult
    private func perform(_ action: PanelPluginLibrary.Change, in store: PanelPluginStore,
                         expecting original: PanelPluginLibrary, now: Date = .now) -> Bool {
        do {
            try store.perform(action, expecting: original, now: now)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

struct PanelPluginCenter<Header: View>: View {
    let store: PanelPluginStore
    @ViewBuilder let header: () -> Header
    @State var session = PanelPluginSession()
    @Environment(\.colorScheme) private var scheme
    @State private var activity = PanelActivityState()
    @State private var windowID: ObjectIdentifier?

    var body: some View {
        VStack(spacing: 0) {
            if let draft = session.draft {
                PanelPluginEditor(draft: draft, active: activity.isActive, onCancel: {
                    session.draft = nil
                    session.errorMessage = nil
                }, onSave: { session.save(to: store) })
            } else {
                header()
                Divider()
                if let error = store.loadError {
                    VStack(spacing: 12) {
                        Text(error.localizedDescription)
                        Button(L10n.localized(zh: "重新读取", en: "Reload")) { store.reload() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    collection
                }
            }
            if let error = session.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16).padding(.bottom, 10)
                    .accessibilityIdentifier("pluginError")
            }
        }
        .frame(width: 520, height: 440)
        .foregroundStyle(.primary)
        .background(IslandStyle.surface(for: scheme))
        .controlSize(.small)
        .accessibilityIdentifier("pluginCenter")
        .expandedPanelDebugFrame(id: "pluginCenter")
        .onAppear { store.reload() }
        .background(SettingsWindowReader { window in
            guard windowID != ObjectIdentifier(window) else { return }
            DispatchQueue.main.async {
                windowID = ObjectIdentifier(window)
                activity.setWindowVisible(window.isVisible && window.occlusionState.contains(.visible))
            }
        }.frame(width: 0, height: 0))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notice in
            guard let window = notice.object as? NSWindow, windowID == ObjectIdentifier(window) else { return }
            activity.setWindowVisible(window.isVisible && window.occlusionState.contains(.visible))
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in store.reload() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in activity.setSystemAwake(false) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in activity.setSystemAwake(true) }
        .alert(session.confirmation?.title ?? "", isPresented: Binding(
            get: { session.confirmation != nil },
            set: { if !$0 { session.confirmation = nil } }
        ), presenting: session.confirmation) { pending in
            Button(L10n.localized(zh: "取消", en: "Cancel"), role: .cancel) {}
            Button(pending.button, role: .destructive) { session.confirm(pending, in: store) }
        } message: { pending in
            Text(pending.explanation)
        }
    }

    private var collection: some View {
        let library = store.library
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.localized(zh: "离线可用 · 添加后可选显示位置", en: "Offline · Choose where to show each plug-in"))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Toggle(L10n.localized(zh: "只看已添加 (\(library.installed.count))",
                                      en: "Added only (\(library.installed.count))"), isOn: $session.onlyInstalled)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("pluginInstalledOnly")
            }
            if session.onlyInstalled && library.installed.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "puzzlepiece.extension").font(.title).foregroundStyle(.secondary)
                    Text(L10n.localized(zh: "还没有添加插件", en: "No plug-ins added"))
                    Button(L10n.localized(zh: "浏览全部插件", en: "Browse All")) { session.onlyInstalled = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .expandedPanelDebugFrame(id: "pluginEmpty")
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(PanelPluginID.allCases) { id in
                            if !session.onlyInstalled || library.plugin(id) != nil {
                                card(id, library: library)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .expandedPanelDebugFrame(id: "pluginList")
            }
            Text(L10n.localized(zh: "常驻只占一行，歌词、字幕和活动提醒优先。插件设置不会随布局导出。",
                                en: "Lyrics, captions and alerts take priority. Layout exports exclude plug-in settings."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func card(_ id: PanelPluginID, library: PanelPluginLibrary) -> some View {
        let installed = library.plugin(id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: id.icon).foregroundStyle(id.tint)
                Text(id.title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                if let installed {
                    Toggle(installed.enabled ? L10n.localized(zh: "已启用", en: "Enabled") : L10n.localized(zh: "已停用", en: "Disabled"),
                           isOn: Binding(get: { installed.enabled },
                                         set: { session.request(.enable(id, $0), in: store, expecting: library) }))
                        .toggleStyle(.switch)
                        .accessibilityIdentifier("pluginEnable-" + id.rawValue)
                    Button(L10n.localized(zh: "设置", en: "Edit")) { session.edit(id, library: library) }
                        .accessibilityIdentifier("pluginEdit-" + id.rawValue)
                    Button {
                        session.request(.remove(id), in: store, expecting: library)
                    } label: {
                        Image(systemName: "trash").frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.localized(zh: "移除插件", en: "Remove plug-in"))
                    .accessibilityLabel(L10n.localized(zh: "移除\(id.title)", en: "Remove \(id.title)"))
                    .accessibilityIdentifier("pluginRemove-" + id.rawValue)
                } else {
                    Text(L10n.localized(zh: "示例", en: "Preview")).font(.caption).foregroundStyle(.secondary)
                    Button { session.edit(id, library: library) } label: {
                        Label(L10n.localized(zh: "添加…", en: "Add…"), systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("pluginAdd-" + id.rawValue)
                }
            }
            .frame(height: 22)
            PluginTimeline(active: activity.isActive && installed?.enabled != false) { now in
                PanelPluginFace(configuration: installed?.configuration ?? .sample(id, now: now), now: now)
            }
            .frame(height: 62)
            .opacity(installed?.enabled == false ? 0.58 : 1)
            if let installed {
                HStack(spacing: 22) {
                    Toggle(L10n.localized(zh: "显示在概览", en: "Show in Overview"),
                           isOn: Binding(get: { installed.inOverview },
                                         set: { session.request(.overview(id, $0), in: store, expecting: library) }))
                        .accessibilityIdentifier("pluginOverviewToggle-" + id.rawValue)
                    Toggle(L10n.localized(zh: "常驻小岛", en: "Pin to Island"),
                           isOn: Binding(get: { library.pinnedID == id },
                                         set: { session.request(.pin(id, $0), in: store, expecting: library) }))
                        .accessibilityIdentifier("pluginPin-" + id.rawValue)
                }
                .toggleStyle(.checkbox)
                .disabled(!installed.enabled)
                .frame(height: 18)
            } else {
                Text(id == .dualClock
                     ? L10n.localized(zh: "同时查看两地时间、日期和时差，自动跟随夏令时。", en: "Compare local dates and times with daylight saving adjustments.")
                     : L10n.localized(zh: "设置项目名称与截止时间，按分钟查看剩余时间。", en: "Name a project and track time remaining to the minute."))
                    .font(.caption).foregroundStyle(.secondary).frame(height: 18)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        .expandedPanelDebugFrame(id: "pluginCard-" + id.rawValue)
    }
}

struct StandalonePluginCenter: View {
    let store: PanelPluginStore
    let onClose: () -> Void
    var body: some View {
        PanelPluginCenter(store: store) {
            HStack {
                Label(L10n.pluginMarket, systemImage: "puzzlepiece.extension").font(.headline)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 24, height: 24) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.localized(zh: "关闭插件集市", en: "Close Plug-ins"))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
    }
}
