import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum PanelPluginTab: Hashable {
    case discover, added, community
}

@Observable @MainActor
final class PanelPluginSession {
    struct Confirmation {
        let original: PanelPluginLibrary
        let action: PanelPluginLibrary.Change
        let title: String
        let explanation: String
        let button: String
        var destructive = true
    }

    let community: PluginCommunityFeed
    var tab: PanelPluginTab = .discover
    var showingSubscription = false {
        didSet {
            if showingSubscription {
                importGeneration += 1
                statusMessage = nil
                errorMessage = nil
            }
        }
    }
    var sortByUpdate = false
    var onlyUpdates = false

    init(community: PluginCommunityFeed? = nil) {
        self.community = community ?? .shared
    }
    var query = ""
    var category: PanelPluginCategory?
    // 同一 ID 可能同时出现在示例、订阅目录和本机库中，刷新时不能换成另一条记录。
    private struct DetailSelection {
        let id: PanelPluginWorkID
        var origin: PanelPluginOrigin
        var installed: Bool
        let subscription: PanelPluginOrigin?
    }

    private var detail: DetailSelection?
    var detailID: PanelPluginWorkID? { detail?.id }
    var draft: PanelPluginDraft?
    var creator: PanelPluginCreatorDraft?
    var pendingImport: PanelPluginImportPreview?
    var confirmation: Confirmation?
    var statusMessage: String?
    var errorMessage: String?
    private(set) var samples: [PanelPluginManifest] = []
    private(set) var official: OfficialPluginCatalog?
    @ObservationIgnored private var didLoadSamples = false
    @ObservationIgnored private var importGeneration = 0

    /// 兼容旧入口：只看已添加。
    var onlyInstalled: Bool {
        get { tab == .added }
        set { tab = newValue ? .added : .discover }
    }

    private static func isUserCancelled(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
    }

    /// 随应用分发的示例清单只在打开集市时读取；若读取失败不永久锁死，下次打开可重试。
    func loadSamplesIfNeeded() {
        if official == nil {
            // 索引缺失或不兼容时仍可使用宿主登记的插件，不影响本地库与订阅。
            official = try? OfficialPluginCatalog.load()
        }
        guard !didLoadSamples else { return }
        do {
            samples = try PanelPluginCatalog.loadSamples()
            didLoadSamples = true
        } catch {
            NSLog("XNook PanelPluginCatalog loadSamples failed: %@", error.localizedDescription)
        }
    }

    /// 已安装记录优先展示本机状态，远端候选版本单独用于预览，不能直接替换。
    func entries(library: PanelPluginLibrary) -> [PanelPluginCatalogEntry] {
        var catalog = (official?.entries ?? PanelPluginCatalog.builtinEntries())
            + samples.map { PanelPluginCatalogEntry(manifest: $0, origin: .sample) }
        if let directory = community.catalog, let origin = community.origin {
            let existing = Set(catalog.map(\.id))
            catalog += directory.entries.compactMap { entry in
                existing.contains(entry.manifest.id) ? nil : PanelPluginCatalogEntry(manifest: entry.manifest, origin: origin)
            }
        }
        var list = catalog.map { entry -> PanelPluginCatalogEntry in
            guard let installed = library.plugin(entry.id) else { return entry }
            return PanelPluginCatalogEntry(manifest: installed.manifest, origin: installed.origin)
        }
        for installed in library.installed where !list.contains(where: { $0.id == installed.id }) {
            list.append(PanelPluginCatalogEntry(manifest: installed.manifest, origin: installed.origin))
        }
        return list
    }

    // 订阅源可以沿用示例 ID。列表和详情共用同一套来源选择规则。
    private func subscriptionEntry(_ item: PluginCommunityCatalog.Entry, origin: PanelPluginOrigin,
                                   library: PanelPluginLibrary) -> PanelPluginCatalogEntry {
        if let installed = library.plugin(item.manifest.id) {
            return PanelPluginCatalogEntry(manifest: installed.manifest, origin: installed.origin)
        }
        return PanelPluginCatalogEntry(manifest: item.manifest, origin: origin)
    }

    private func catalogEntry(_ id: PanelPluginWorkID, in library: PanelPluginLibrary) -> PanelPluginCatalogEntry? {
        if tab == .community, community.configured {
            guard let item = community.entry(id), let origin = community.origin else { return nil }
            return subscriptionEntry(item, origin: origin, library: library)
        }
        if tab == .added, library.plugin(id) == nil { return nil }
        return entries(library: library).first { $0.id == id }
    }

    func detailEntry(library: PanelPluginLibrary) -> PanelPluginCatalogEntry? {
        guard let detail, detail.installed == (library.plugin(detail.id) != nil),
              tab != .community || detail.subscription == community.origin,
              let entry = catalogEntry(detail.id, in: library), entry.origin == detail.origin else { return nil }
        return entry
    }

    func visibleEntries(library: PanelPluginLibrary) -> [PanelPluginCatalogEntry] {
        var list: [PanelPluginCatalogEntry]
        switch tab {
        case .discover:
            list = entries(library: library)
        case .added:
            list = entries(library: library).filter {
                guard let installed = library.plugin($0.id) else { return false }
                return !onlyUpdates || community.update(for: installed) != nil
            }
        case .community where !community.configured:
            list = entries(library: library).filter { $0.origin == .sample }
        case .community:
            guard let directory = community.catalog, let origin = community.origin else { return [] }
            list = directory.entries.sorted {
                let a = sortByUpdate ? $0.updatedOn : $0.publishedOn
                let b = sortByUpdate ? $1.updatedOn : $1.publishedOn
                return a == b ? $0.manifest.id.rawValue < $1.manifest.id.rawValue : a > b
            }.map { subscriptionEntry($0, origin: origin, library: library) }
        }
        if let category { list = list.filter { $0.manifest.category == category } }
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        if !terms.isEmpty {
            list = list.filter { entry in
                let manifest = entry.manifest
                var fields = [manifest.name, manifest.nameEN ?? "", manifest.author, manifest.summary,
                              manifest.summaryEN ?? "", manifest.id.rawValue, manifest.kind.title,
                              manifest.category.title, manifest.category.rawValue, manifest.kind.rawValue]
                if entry.origin == .builtin {
                    fields += ["官方", "official"] + (official?.works[entry.id]?.keywords ?? [])
                }
                return terms.allSatisfy { word in fields.contains { $0.localizedCaseInsensitiveContains(word) } }
            }
        }
        return list
    }

    func previewSubscription(_ manifest: PanelPluginManifest, library: PanelPluginLibrary) {
        statusMessage = nil
        pendingImport = nil
        guard let origin = community.origin, let source = community.source,
              community.entry(manifest.id)?.manifest == manifest, !community.busy else {
            errorMessage = PluginSubscriptionError.changed.localizedDescription
            return
        }
        guard library.plugin(manifest.id).map({ $0.origin == origin }) ?? true else {
            errorMessage = L10n.localized(zh: "该 ID 已由其他来源的作品使用。", en: "A work from another source uses this ID.")
            return
        }
        let label = origin.badge + " · " + (source.url.host ?? "") + " · " + String(source.identity.prefix(10))
        importManifest(manifest, sourceName: label, origin: origin, library: library)
    }

    func addOfficial(_ entry: PanelPluginCatalogEntry, in store: PanelPluginStore,
                     expecting library: PanelPluginLibrary, now: Date = .now) {
        importGeneration += 1
        statusMessage = nil
        guard entry.origin == .builtin, library.plugin(entry.id) == nil else {
            errorMessage = PanelPluginError.changed.localizedDescription
            return
        }
        guard perform(.install(entry.manifest, origin: .builtin), in: store, expecting: library, now: now) else { return }
        if detailID == entry.id { detail?.installed = true }
        let name = entry.manifest.displayName
        statusMessage = L10n.localized(zh: "「\(name)」已添加到概览。点「管理」可调整显示位置。",
                                       en: "Added \(name) to Overview. Choose Manage to change its placement.")
    }

    func edit(_ kind: PanelPluginKind, library: PanelPluginLibrary, now: Date = .now) {
        if kind.systemMetric != nil { return openDetail(.builtin(kind), in: library) }
        importGeneration += 1
        let id = PanelPluginWorkID.builtin(kind)
        let existing = library.plugin(id)
        errorMessage = nil
        statusMessage = nil
        draft = PanelPluginDraft(manifest: existing?.manifest ?? .builtin(kind), workID: existing?.id,
                                 saved: existing?.configuration, original: library, now: now)
    }

    func edit(_ id: PanelPluginWorkID, library: PanelPluginLibrary, now: Date = .now) {
        importGeneration += 1
        guard let entry = library.plugin(id) else {
            errorMessage = PanelPluginError.changed.localizedDescription
            return
        }
        if entry.kind.systemMetric != nil { return openInstalledDetail(id, in: library) }
        errorMessage = nil
        statusMessage = nil
        draft = PanelPluginDraft(manifest: entry.manifest, workID: id, saved: entry.configuration,
                                 original: library, now: now)
    }

    func save(to store: PanelPluginStore, now: Date = .now) {
        guard let draft else { return }
        let change: PanelPluginLibrary.Change = draft.workID.map { .edit($0, draft.configuration) }
            ?? .save(draft.configuration, showNewInOverview: true)
        guard perform(change, in: store, expecting: draft.original, now: now) else { return }
        if detailID == draft.manifest.id { detail?.installed = true }
        let name = draft.manifest.displayName
        statusMessage = draft.isNew
            ? L10n.localized(zh: "已添加「\(name)」。", en: "Added “\(name)”.")
            : L10n.localized(zh: "已保存「\(name)」的设置。", en: "Saved settings for “\(name)”.")
        self.draft = nil
    }

    func request(_ action: PanelPluginLibrary.Change, in store: PanelPluginStore, expecting original: PanelPluginLibrary) {
        errorMessage = nil
        statusMessage = nil
        switch action {
        case .remove(let id):
            let name = original.plugin(id)?.name ?? id.rawValue
            confirmation = Confirmation(original: original, action: action,
                title: L10n.localized(zh: "移除「\(name)」？", en: "Remove \(name)?"),
                explanation: L10n.localized(zh: "此作品的本地设置将被清除。若想保留设置，可以先停用。",
                                             en: "This clears the work’s local settings. Disable it to keep them."),
                button: L10n.localized(zh: "移除", en: "Remove"), destructive: true)
        case .rollback(let id):
            guard let entry = original.plugin(id), let previous = entry.rollbackManifest else {
                perform(action, in: store, expecting: original)
                return
            }
            confirmation = Confirmation(original: original, action: action,
                title: L10n.localized(zh: "将「\(entry.name)」回退到 \(previous.version.description)？",
                                       en: "Roll back \(entry.name) to \(previous.version.description)?"),
                explanation: L10n.localized(zh: "将恢复更新前的版本，保留当前本机设置和显示位置。",
                                             en: "Restores the previous version and keeps your local settings and placement."),
                button: L10n.localized(zh: "回退", en: "Roll Back"), destructive: false)
        case .pin(let next, true) where original.pinnedID != nil && original.pinnedID != next:
            guard let current = original.pinnedID else { return }
            let nextName = original.plugin(next)?.name ?? next.rawValue
            let currentName = original.plugin(current)?.name ?? current.rawValue
            confirmation = Confirmation(original: original, action: action,
                title: L10n.localized(zh: "将「\(nextName)」设为常驻？", en: "Pin \(nextName)?"),
                explanation: L10n.localized(zh: "小岛只常驻一个作品。「\(currentName)」将取消常驻，仍可继续使用。",
                                             en: "Only one work can be pinned. \(currentName) will stay enabled."),
                button: L10n.localized(zh: "替换常驻", en: "Replace Pin"), destructive: false)
        default:
            perform(action, in: store, expecting: original)
        }
    }

    func confirm(_ pending: Confirmation, in store: PanelPluginStore) {
        confirmation = nil
        guard perform(pending.action, in: store, expecting: pending.original) else { return }
        switch pending.action {
        case .remove(let id):
            if detailID == id { detail = nil }
            statusMessage = L10n.localized(zh: "已移除作品。", en: "Work removed.")
        case .rollback(let id):
            if let entry = store.library.plugin(id) {
                if detailID == id { detail?.origin = entry.origin }
                statusMessage = L10n.localized(zh: "已将「\(entry.name)」回退到 \(entry.version.description)。",
                                               en: "Rolled back \(entry.name) to \(entry.version.description).")
            }
        case .pin(let id, true):
            if let entry = store.library.plugin(id) {
                statusMessage = L10n.localized(zh: "已将「\(entry.name)」设为常驻小岛。",
                                               en: "Pinned \(entry.name) to the island.")
            }
        default:
            break
        }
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

    private func resolveImport(_ work: () throws -> PanelPluginImportPreview) {
        importGeneration += 1
        errorMessage = nil
        statusMessage = nil
        do {
            pendingImport = try work()
            detail = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importData(_ data: Data, sourceName: String?, origin: PanelPluginOrigin, library: PanelPluginLibrary) {
        resolveImport {
            try PanelPluginImport.resolve(data: data, origin: origin, library: library, sourceName: sourceName)
        }
    }

    func importManifest(_ manifest: PanelPluginManifest, sourceName: String?, origin: PanelPluginOrigin,
                        library: PanelPluginLibrary) {
        resolveImport {
            try PanelPluginImport.resolve(manifest: manifest, origin: origin, library: library, sourceName: sourceName)
        }
    }

    fileprivate var canAcceptAsyncImport: Bool {
        creator == nil && draft == nil && confirmation == nil && !showingSubscription
    }

    func beginAsyncImport() -> Int {
        importGeneration += 1
        return importGeneration
    }

    fileprivate func isCurrentImport(_ generation: Int) -> Bool {
        generation == importGeneration && canAcceptAsyncImport
    }

    func importFile(_ url: URL, store: PanelPluginStore, generation: Int? = nil) async {
        let token = generation ?? beginAsyncImport()
        let name = url.lastPathComponent
        do {
            let manifest = try await Task.detached(priority: .userInitiated) {
                try PanelPluginManifest.read(from: url)
            }.value
            store.reload()
            guard isCurrentImport(token), store.loadError == nil else { return }
            importManifest(manifest, sourceName: name, origin: .imported, library: store.library)
        } catch {
            guard isCurrentImport(token) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func confirmImport(in store: PanelPluginStore, now: Date = .now) {
        importGeneration += 1
        guard let preview = pendingImport else { return }
        errorMessage = nil
        guard community.isCurrent(preview) else {
            pendingImport = nil
            errorMessage = PluginSubscriptionError.changed.localizedDescription
            return
        }
        if case .alreadyInstalled(let version) = preview.action {
            pendingImport = nil
            detail = nil
            statusMessage = L10n.localized(zh: "该作品 \(version) 已安装，无需重复添加。",
                                           en: "Version \(version) is already installed.")
            return
        }
        guard let change = PanelPluginImport.change(for: preview),
              perform(change, in: store, expecting: preview.original, now: now) else { return }
        let name = preview.manifest.displayName
        switch preview.action {
        case .install:
            statusMessage = L10n.localized(zh: "已添加「\(name)」。可点「设置」调整本机内容。",
                                           en: "Added \(name). Choose Edit to customize it.")
        case .update(let previous):
            if store.library.plugin(preview.manifest.id)?.canRollback == true {
                statusMessage = L10n.localized(zh: "已将「\(name)」更新到 \(preview.manifest.version.description)，可在详情中回退到 \(previous)。",
                                               en: "Updated \(name) to \(preview.manifest.version.description). You can roll back to \(previous) in Details.")
            } else {
                statusMessage = L10n.localized(zh: "已更新「\(name)」。旧版已撤回，请手动启用新版。",
                                               en: "Updated \(name). The previous version was withdrawn. Enable the new version when ready.")
            }
        case .alreadyInstalled:
            break
        }
        pendingImport = nil
        detail = nil
    }

    func cancelImport() {
        importGeneration += 1
        pendingImport = nil
    }

    func startCreating() {
        importGeneration += 1
        errorMessage = nil
        statusMessage = nil
        draft = nil
        detail = nil
        pendingImport = nil
        creator = PanelPluginCreatorDraft()
    }

    func cancelCreating() {
        creator = nil
        errorMessage = nil
    }

    private func finishExport(to url: URL) {
        creator = nil
        errorMessage = nil
        statusMessage = L10n.localized(zh: "已导出「\(url.lastPathComponent)」，可分享给其他用户导入。",
                                       en: "Exported “\(url.lastPathComponent)”. Share it to import on another Mac.")
    }

    func handleExport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            finishExport(to: url)
        case .failure(let error):
            if !Self.isUserCancelled(error) {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 测试直接写出导出文件，不经过系统保存面板。
    @discardableResult
    func exportCreator(to url: URL) -> Bool {
        guard let creator else { return false }
        do {
            let data = try creator.encoded()
            try data.write(to: url, options: .atomic)
            finishExport(to: url)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func openDetail(_ id: PanelPluginWorkID, in library: PanelPluginLibrary) {
        guard let entry = catalogEntry(id, in: library) else { return closeDetail() }
        openDetail(entry, in: library)
    }

    fileprivate func openDetail(_ entry: PanelPluginCatalogEntry, in library: PanelPluginLibrary) {
        importGeneration += 1
        errorMessage = nil
        statusMessage = nil
        detail = DetailSelection(id: entry.id, origin: entry.origin, installed: library.plugin(entry.id) != nil,
                                 subscription: tab == .community ? community.origin : nil)
    }

    func openInstalledDetail(_ id: PanelPluginWorkID, in library: PanelPluginLibrary) {
        tab = .added
        openDetail(id, in: library)
    }

    func closeDetail() {
        importGeneration += 1
        detail = nil
    }
}

struct PanelPluginCenter<Header: View>: View {
    let store: PanelPluginStore
    @ViewBuilder let header: () -> Header
    @State var session = PanelPluginSession()
    @Environment(\.colorScheme) private var scheme
    @State private var activity = PanelActivityState()
    @State private var windowID: ObjectIdentifier?
    @State private var showsImporter = false
    @State private var isDropTargeted = false

    @MainActor init(store: PanelPluginStore, session: PanelPluginSession? = nil,
         @ViewBuilder header: @escaping () -> Header) {
        self.store = store
        self._session = State(initialValue: session ?? PanelPluginSession())
        self.header = header
    }

    var body: some View {
        let detail = session.detailEntry(library: store.library)
        VStack(spacing: 0) {
            if let draft = session.draft {
                PanelPluginEditor(draft: draft, active: activity.isActive, onCancel: {
                    session.draft = nil
                    session.errorMessage = nil
                }, onSave: { session.save(to: store) })
            } else if let creator = session.creator {
                PanelPluginCreatorView(draft: creator, active: activity.isActive,
                    onCancel: { session.cancelCreating() },
                    onExport: { result in session.handleExport(result) })
            } else {
                let library = store.library
                header()
                Divider()
                if let error = store.loadError {
                    VStack(spacing: 12) {
                        Text(error.localizedDescription)
                        Button(L10n.localized(zh: "重新读取", en: "Reload")) { store.reload() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .expandedPanelDebugFrame(id: "pluginLoadError")
                } else if session.showingSubscription {
                    PluginCommunitySettings(feed: session.community, store: store) { session.showingSubscription = false }
                } else if let pending = session.pendingImport {
                    PanelPluginImportView(preview: pending, active: activity.isActive,
                        onCancel: { session.cancelImport() },
                        onConfirm: { session.confirmImport(in: store) })
                } else if let entry = detail {
                    PanelPluginDetailView(entry: entry, installed: library.plugin(entry.id),
                        pinned: library.pinnedID == entry.id,
                        active: activity.isActive,
                        onBack: { session.closeDetail() },
                        onAdd: { add(entry, expecting: library) },
                        onEdit: {
                            if library.plugin(entry.id) == nil {
                                session.edit(entry.manifest.kind, library: library)
                            } else {
                                session.edit(entry.id, library: library)
                            }
                        },
                        onRequest: { action in
                            session.request(action, in: store, expecting: library)
                        }, community: session.community,
                        onUpdate: { session.previewSubscription($0, library: library) })
                } else {
                    collection
                }
            }
            if let error = session.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .accessibilityIdentifier("pluginError")
            } else if let status = session.statusMessage {
                Text(status).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .accessibilityIdentifier("pluginStatus")
            }
        }
        .frame(width: 520, height: 440)
        .foregroundStyle(.primary)
        .background(IslandStyle.surface(for: scheme))
        .controlSize(.small)
        .accessibilityIdentifier("pluginCenter")
        .expandedPanelDebugFrame(id: "pluginCenter")
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .onAppear {
            session.loadSamplesIfNeeded()
            store.reload()
        }
        .task { await session.community.restore(in: store) }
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
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            store.reload()
        }
        .onChange(of: session.detailID != nil && detail == nil, initial: true) { _, invalid in
            if invalid { session.closeDetail() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in activity.setSystemAwake(false) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in activity.setSystemAwake(true) }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): Task { await session.importFile(url, store: store) }
            case .failure(let error):
                let nsError = error as NSError
                if !(nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError) {
                    session.errorMessage = error.localizedDescription
                }
            }
        }
        .alert(session.confirmation?.title ?? "", isPresented: Binding(
            get: { session.confirmation != nil },
            set: { if !$0 { session.confirmation = nil } }
        ), presenting: session.confirmation) { pending in
            Button(L10n.localized(zh: "取消", en: "Cancel"), role: .cancel) {}
            Button(pending.button, role: pending.destructive ? .destructive : nil) {
                session.confirm(pending, in: store)
            }
        } message: { pending in
            Text(pending.explanation)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard session.canAcceptAsyncImport, store.loadError == nil else { return false }
        guard providers.count == 1, let provider = providers.first,
              provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
            return false
        }
        let generation = session.beginAsyncImport()
        _ = provider.loadObject(ofClass: URL.self) { url, error in
            Task { @MainActor in
                guard session.isCurrentImport(generation), store.loadError == nil else { return }
                guard let url else {
                    session.errorMessage = error?.localizedDescription ?? PanelPluginFileError.unreadable.localizedDescription
                    return
                }
                guard url.pathExtension.lowercased() == "json" else {
                    session.errorMessage = PanelPluginFileError.unreadable.localizedDescription
                    return
                }
                await session.importFile(url, store: store, generation: generation)
            }
        }
        return true
    }

    private func add(_ entry: PanelPluginCatalogEntry, expecting library: PanelPluginLibrary) {
        switch entry.origin {
        case .builtin:
            session.addOfficial(entry, in: store, expecting: library)
        case .community:
            session.previewSubscription(entry.manifest, library: library)
        case .sample, .imported:
            session.importManifest(entry.manifest, sourceName: nil, origin: entry.origin, library: library)
        }
    }

    private var collection: some View {
        let library = store.library
        let items = session.visibleEntries(library: library)
        let featured = session.tab == .discover ? items.filter { $0.origin == .builtin } : []
        let rows = session.tab == .discover ? items.filter { $0.origin != .builtin } : items
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker(L10n.localized(zh: "插件视图", en: "Plug-in view"), selection: $session.tab) {
                    Text(L10n.localized(zh: "发现", en: "Discover")).tag(PanelPluginTab.discover)
                    Text(L10n.localized(zh: "社区", en: "Community")).tag(PanelPluginTab.community)
                    Text(L10n.localized(zh: "已添加 (\(library.installed.count))", en: "Added (\(library.installed.count))"))
                        .tag(PanelPluginTab.added)
                }
                .pickerStyle(.segmented).labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("pluginTabs")
                Spacer(minLength: 4)
                Button { showsImporter = true } label: {
                    Label(L10n.localized(zh: "导入…", en: "Import…"), systemImage: "square.and.arrow.down")
                }
                .help(L10n.localized(zh: "导入本地作品文件", en: "Import a local work file"))
                .accessibilityIdentifier("pluginImport")
                Button { session.startCreating() } label: {
                    Label(L10n.localized(zh: "创作…", en: "Create…"), systemImage: "hammer")
                }
                .help(L10n.localized(zh: "用模板创作并导出作品", en: "Create and export a work from a template"))
                .accessibilityIdentifier("pluginCreate")
            }
            .frame(height: 24)
            searchBar
            if session.tab == .community {
                PluginCommunityBar(session: session, store: store)
            }
            if items.isEmpty {
                emptyState(library: library)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            if !featured.isEmpty {
                                OfficialPluginShelf(entries: featured, catalog: session.official, library: library,
                                    open: { session.openDetail($0, in: library) },
                                    add: { add($0, expecting: library) })
                            }
                            if !featured.isEmpty, let first = rows.first {
                                Button { scroll.scrollTo(first.id, anchor: .top) } label: {
                                    HStack(spacing: 6) {
                                        Text(L10n.localized(zh: "更多作品", en: "More Works")).font(.headline)
                                        Text("(\(rows.count))").foregroundStyle(.secondary)
                                        Spacer()
                                        Image(systemName: "chevron.down").font(.caption)
                                    }
                                    .frame(height: 51)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("pluginShowMore")
                                .expandedPanelDebugFrame(id: "pluginShowMore")
                            }
                            ForEach(rows) { entry in
                                row(entry, library: library).id(entry.id)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .id(session.tab)
                }
                .frame(maxHeight: .infinity)
                .expandedPanelDebugFrame(id: "pluginList")
            }
            Text(L10n.localized(zh: "离线可用 · 常驻只占一行，歌词、字幕和活动提醒优先 · 作品不含脚本",
                                en: "Works offline · Lyrics, captions and alerts take priority over pins · No scripts"))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                .accessibilityIdentifier("pluginFootnote")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                TextField(L10n.localized(zh: "搜索名称或作者", en: "Search name or author"), text: $session.query)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("pluginSearch")
                if !session.query.isEmpty {
                    Button { session.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.localized(zh: "清除搜索", en: "Clear search"))
                    .accessibilityIdentifier("pluginSearchClear")
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 7))
            Picker(L10n.localized(zh: "分类", en: "Category"), selection: $session.category) {
                Text(L10n.localized(zh: "全部分类", en: "All Categories")).tag(Optional<PanelPluginCategory>.none)
                ForEach(PanelPluginCategory.allCases) { category in
                    Text(category.title).tag(Optional(category))
                }
            }
            .pickerStyle(.menu).labelsHidden()
            .frame(width: 128)
            .accessibilityIdentifier("pluginCategory")
            if session.tab == .added && (session.onlyUpdates || libraryHasUpdates) {
                Toggle(L10n.localized(zh: "可更新", en: "Updates"), isOn: $session.onlyUpdates)
                    .toggleStyle(.button)
                    .accessibilityIdentifier("pluginUpdatesFilter")
            }
        }
    }

    private var libraryHasUpdates: Bool {
        store.library.installed.contains { session.community.update(for: $0) != nil }
    }

    @ViewBuilder
    private func emptyState(library: PanelPluginLibrary) -> some View {
        VStack(spacing: 10) {
            Image(systemName: session.tab == .added && library.installed.isEmpty
                  ? "puzzlepiece.extension" : "magnifyingglass")
                .font(.title).foregroundStyle(.secondary)
            if session.tab == .added && library.installed.isEmpty {
                Text(L10n.localized(zh: "还没有添加作品", en: "No works added yet"))
                Button(L10n.localized(zh: "浏览发现", en: "Browse Discover")) { session.tab = .discover }
                    .accessibilityIdentifier("pluginBrowseAll")
            } else if session.tab == .community && session.community.configured && session.community.catalog?.entries.isEmpty != false {
                if session.community.busy {
                    Text(L10n.localized(zh: "正在验证目录…", en: "Verifying catalog…"))
                } else if session.community.catalog == nil {
                    Text(L10n.localized(zh: "目录暂不可用，请刷新或检查订阅。", en: "Catalog unavailable. Refresh or check your subscription."))
                } else {
                    Text(L10n.localized(zh: "这个订阅源暂时没有上架作品。", en: "This catalog currently has no works."))
                }
            } else {
                Text(L10n.localized(zh: "没有匹配的作品，试试其他关键词或分类。",
                                    en: "No matching works. Try another search or category."))
                Button(L10n.localized(zh: "清除筛选", en: "Clear Filters")) {
                    session.query = ""
                    session.category = nil
                    session.onlyUpdates = false
                }
                .accessibilityIdentifier("pluginClearFilters")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .expandedPanelDebugFrame(id: session.tab == .added && library.installed.isEmpty ? "pluginEmpty" : "pluginEmptyFiltered")
    }

    private func placement(_ installed: InstalledPanelPlugin, library: PanelPluginLibrary) -> String {
        guard installed.enabled else { return L10n.localized(zh: "已停用", en: "Disabled") }
        var places: [String] = []
        if installed.inOverview { places.append(L10n.localized(zh: "概览", en: "Overview")) }
        if library.pinnedID == installed.id { places.append(L10n.localized(zh: "常驻小岛", en: "Pinned")) }
        return places.isEmpty ? L10n.localized(zh: "尚未选择显示位置", en: "No placement selected")
                              : places.joined(separator: " · ")
    }

    private func row(_ entry: PanelPluginCatalogEntry, library: PanelPluginLibrary) -> some View {
        let installed = library.plugin(entry.id)
        let manifest = entry.manifest
        return HStack(spacing: 10) {
            Image(systemName: manifest.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(manifest.kind.tint)
                .frame(width: 34, height: 34)
                .background(manifest.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(manifest.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text("v" + manifest.version.description)
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
                        .lineLimit(1).fixedSize()
                    PluginOriginBadge(origin: entry.origin)
                    if installed?.withdrawn == true {
                        Text(L10n.localized(zh: "已撤回", en: "Withdrawn")).font(.caption).foregroundStyle(.red)
                    } else if installed?.canRollback == true {
                        Text(L10n.localized(zh: "可回退", en: "Rollback ready"))
                            .font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1).fixedSize()
                    }
                }
                if let installed, entry.origin == .builtin {
                    Text(placement(installed, library: library))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(session.official?.works[entry.id]?.displaySubtitle ?? manifest.displaySummary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(manifest.author + " · " + manifest.kind.title)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(session.tab == .community ? session.community.subtitle(for: entry) : manifest.displaySummary)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if let installed {
                    if session.tab == .added {
                        Toggle(installed.enabled ? L10n.localized(zh: "已启用", en: "Enabled")
                                                 : L10n.localized(zh: "已停用", en: "Disabled"),
                               isOn: Binding(get: { installed.enabled }, set: { value in
                                   session.request(.enable(entry.id, value), in: store, expecting: library)
                               }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                            .accessibilityIdentifier("pluginEnable-" + entry.id.rawValue)
                            .disabled(installed.withdrawn == true)
                    } else {
                        Text(installed.enabled ? L10n.localized(zh: "已添加", en: "Added")
                                               : L10n.localized(zh: "已停用", en: "Disabled"))
                            .font(.caption).foregroundStyle(installed.enabled ? Color.secondary : Color.orange)
                            .fixedSize()
                    }
                    if let update = session.community.update(for: installed) {
                        Button(L10n.localized(zh: "更新", en: "Update")) {
                            session.previewSubscription(update, library: library)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("pluginUpdate-" + entry.id.rawValue)
                    } else if installed.kind.systemMetric == nil {
                        Button(L10n.localized(zh: "设置", en: "Edit")) { session.edit(entry.id, library: library) }
                            .accessibilityIdentifier("pluginEdit-" + entry.id.rawValue)
                    }
                } else {
                    Button(L10n.localized(zh: "添加", en: "Add")) {
                        add(entry, expecting: library)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("pluginAdd-" + entry.id.rawValue)
                }
                if manifest.kind.systemMetric != nil {
                    Button(L10n.localized(zh: "管理", en: "Manage")) { session.openDetail(entry, in: library) }
                        .accessibilityIdentifier("pluginManage-" + entry.id.rawValue)
                } else {
                    Button { session.openDetail(entry, in: library) } label: {
                        Image(systemName: "info.circle").frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.localized(zh: "查看详情", en: "View Details"))
                    .accessibilityLabel(L10n.localized(zh: "查看\(manifest.displayName)详情", en: "View details for \(manifest.displayName)"))
                    .accessibilityIdentifier("pluginDetail-" + entry.id.rawValue)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        .expandedPanelDebugFrame(id: "pluginRow-" + entry.id.rawValue)
    }
}

struct PluginOriginBadge: View {
    let origin: PanelPluginOrigin

    var body: some View {
        Text(origin.badge)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .fixedSize()
    }
}

private struct PluginMetaRow: View {
    let label: String
    let value: String
    var lineLimit: Int?
    var expand = false
    var selectable = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Group {
                if selectable {
                    Text(value).textSelection(.enabled)
                } else {
                    Text(value)
                }
            }
            .font(.caption)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: expand ? .infinity : nil, alignment: .leading)
    }
}

private struct PluginPreviewCard: View {
    let configuration: PanelPluginConfiguration
    let active: Bool
    let workID: PanelPluginWorkID
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        PluginTimeline(active: active && configuration.kind.systemMetric == nil) { now in
            PanelPluginFace(configuration: configuration, now: now, workID: workID, active: active)
        }
        .frame(height: 54)
        .padding(.horizontal, 14)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct PanelPluginDetailView: View {
    let entry: PanelPluginCatalogEntry
    let installed: InstalledPanelPlugin?
    let pinned: Bool
    let active: Bool
    let onBack: () -> Void
    let onAdd: () -> Void
    let onEdit: () -> Void
    let onRequest: (PanelPluginLibrary.Change) -> Void
    var community: PluginCommunityFeed? = nil
    var onUpdate: (PanelPluginManifest) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme

    private var manifest: PanelPluginManifest { entry.manifest }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    Label(L10n.back, systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pluginDetailBack")
                Text(L10n.localized(zh: "作品详情", en: "Work Details")).font(.headline)
                Spacer()
                if let update = community?.update(for: installed) {
                    Button(L10n.localized(zh: "预览更新", en: "Preview Update") + " v" + update.version.description) {
                        onUpdate(update)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("pluginDetailUpdate")
                }
            }
            .frame(height: 36)
            .padding(.horizontal, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    hero
                    previewFace
                    Text(manifest.displaySummary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    metadata
                    if let installed {
                        installedSection(installed)
                    } else {
                        uninstalledSection
                    }
                    if let community, let note = community.detailNote(for: entry, installed: installed) {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .expandedPanelDebugFrame(id: "pluginDetailContent")
            }
            .frame(maxHeight: .infinity)
            .expandedPanelDebugFrame(id: "pluginDetail")
        }
    }

    private var hero: some View {
        HStack(spacing: 10) {
            Image(systemName: manifest.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(manifest.kind.tint)
                .frame(width: 38, height: 38)
                .background(manifest.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(manifest.displayName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(manifest.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text("· v" + manifest.version.description).font(.caption).foregroundStyle(.secondary)
                        .monospacedDigit().lineLimit(1).fixedSize()
                    PluginOriginBadge(origin: entry.origin)
                }
            }
            Spacer(minLength: 4)
            Text(statusText)
                .font(.caption)
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private var statusText: String {
        guard let installed else { return L10n.localized(zh: "未添加", en: "Not added") }
        if installed.withdrawn == true { return L10n.localized(zh: "已撤回", en: "Withdrawn") }
        return installed.enabled ? L10n.localized(zh: "已添加并启用", en: "Added & enabled")
                                 : L10n.localized(zh: "已添加 · 已停用", en: "Added · disabled")
    }

    private var statusColor: Color {
        guard let installed else { return .secondary }
        return installed.enabled ? .green : .orange
    }

    @ViewBuilder private var previewFace: some View {
        if installed?.enabled == false && manifest.kind.systemMetric != nil {
            Text(L10n.localized(zh: "插件已停用，启用后恢复采样。", en: "Enable this plug-in to resume sampling."))
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        } else {
            PluginPreviewCard(configuration: installed?.configuration
                ?? manifest.initialConfiguration(now: .now)
                ?? PanelPluginConfiguration.sample(manifest.kind, now: .now),
                active: active, workID: entry.id)
        }
    }

    private var metadata: some View {
        let versionValue: String = {
            if let installed, let previous = installed.rollbackManifest {
                return L10n.localized(zh: "v\(installed.version.description)（可回退 v\(previous.version.description)）",
                                      en: "v\(installed.version.description) (rollback v\(previous.version.description))")
            }
            return "v" + manifest.version.description
        }()
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "作品 ID", en: "Work ID"), value: manifest.id.rawValue,
                              lineLimit: 2, expand: true, selectable: true)
                PluginMetaRow(label: L10n.localized(zh: "版本", en: "Version"), value: versionValue,
                              lineLimit: 2, expand: true, selectable: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "卡片类型", en: "Card type"), value: manifest.kind.title,
                              lineLimit: 2, expand: true, selectable: true)
                PluginMetaRow(label: L10n.localized(zh: "分类", en: "Category"), value: manifest.category.title,
                              lineLimit: 2, expand: true, selectable: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "最低兼容", en: "Minimum"), value: "X Nook " + manifest.minimumHostVersion.description,
                              lineLimit: 2, expand: true, selectable: true)
                PluginMetaRow(label: L10n.localized(zh: "许可", en: "License"), value: manifest.license ?? L10n.localized(zh: "未声明", en: "Not declared"),
                              lineLimit: 2, expand: true, selectable: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "默认配置", en: "Defaults"),
                              value: manifest.defaultSummary,
                              lineLimit: 2, expand: true, selectable: true)
                PluginMetaRow(label: L10n.localized(zh: "来源", en: "Source"), value: entry.origin.badge,
                              lineLimit: 2, expand: true, selectable: true)
            }
            PluginMetaRow(label: L10n.localized(zh: "能力声明", en: "Capabilities"),
                          value: manifest.capabilities.map(\.title).joined(separator: L10n.pluginListSeparator),
                          selectable: true)
        }
    }

    private func installedSection(_ installed: InstalledPanelPlugin) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.localized(zh: "本机设置与显示位置", en: "Local settings & placement"))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Toggle(L10n.localized(zh: "已启用", en: "Enabled"),
                       isOn: Binding(get: { installed.enabled }, set: { value in
                           onRequest(.enable(entry.id, value))
                       }))
                    .disabled(installed.withdrawn == true)
                    .accessibilityIdentifier("pluginDetailEnable")
                Toggle(L10n.localized(zh: "显示在概览", en: "Show in Overview"),
                       isOn: Binding(get: { installed.inOverview }, set: { value in
                           onRequest(.overview(entry.id, value))
                       }))
                    .disabled(!installed.enabled)
                    .accessibilityIdentifier("pluginDetailOverview")
                Toggle(L10n.localized(zh: "常驻小岛", en: "Pin to Island"),
                       isOn: Binding(get: { pinned }, set: { value in
                           onRequest(.pin(entry.id, value))
                       }))
                    .disabled(!installed.enabled)
                    .accessibilityIdentifier("pluginDetailPin")
            }
            .toggleStyle(.checkbox)
            HStack(spacing: 8) {
                if installed.kind.systemMetric == nil {
                    Button(L10n.localized(zh: "编辑本机设置…", en: "Edit Local Settings…"), action: onEdit)
                        .accessibilityIdentifier("pluginDetailEdit")
                }
                Spacer()
                if let previous = installed.rollbackManifest {
                    Button(L10n.localized(zh: "回退到 v\(previous.version.description)",
                                          en: "Roll Back to v\(previous.version.description)")) {
                        onRequest(.rollback(entry.id))
                    }
                    .accessibilityIdentifier("pluginRollback-" + entry.id.rawValue)
                }
                Button(L10n.localized(zh: "移除", en: "Remove"), role: .destructive) {
                    onRequest(.remove(entry.id))
                }
                .accessibilityIdentifier("pluginRemove-" + entry.id.rawValue)
            }
            Text(L10n.localized(zh: "停用会隐藏卡片并释放常驻位，保留本机设置。移除会清除该作品的本地设置。",
                                en: "Disabling hides the card and frees the pin while keeping settings. Removing clears this work’s local settings."))
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        .expandedPanelDebugFrame(id: "pluginDetailInstalled")
    }

    private var uninstalledSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button(entry.origin == .builtin ? L10n.localized(zh: "添加到概览", en: "Add to Overview")
                                               : L10n.localized(zh: "添加作品", en: "Add Work"), action: onAdd)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("pluginDetailAdd")
                if entry.origin == .builtin && manifest.kind.systemMetric == nil {
                    Button(L10n.localized(zh: "自定义添加…", en: "Customize…"), action: onEdit)
                        .accessibilityIdentifier("pluginCustomize")
                }
            }
            Text(entry.origin == .builtin
                ? L10n.localized(zh: "添加后在概览中显示。可随时停用、移除或设为常驻，不会替换已有常驻作品。",
                                  en: "Adds to Overview and keeps your current pin. Manage or remove it at any time.")
                : L10n.localized(zh: "确认预览后才保存。默认启用，概览与常驻默认关闭。本机设置只保存在这台 Mac。",
                                  en: "Preview before saving. New works start enabled with Overview and Pin off. Settings stay on this Mac."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        .expandedPanelDebugFrame(id: "pluginDetailAddSection")
    }
}

struct PanelPluginImportView: View {
    let preview: PanelPluginImportPreview
    let active: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var manifest: PanelPluginManifest { preview.manifest }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Label(L10n.localized(zh: "取消", en: "Cancel"), systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pluginImportCancel")
                Text(title).font(.headline)
                Spacer()
                PluginOriginBadge(origin: preview.origin)
            }
            .frame(height: 36)
            .padding(.horizontal, 16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    hero
                    previewFace
                    actionSummary
                    metadata
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Text(footerNote).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .disabled(isAlreadyInstalled)
                    .accessibilityIdentifier("pluginImportConfirm")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .expandedPanelDebugFrame(id: "pluginImportFooter")
        }
        .expandedPanelDebugFrame(id: "pluginImportPreview")
    }

    private var isAlreadyInstalled: Bool {
        if case .alreadyInstalled = preview.action { return true }
        return false
    }

    private var title: String {
        switch preview.action {
        case .install: return L10n.localized(zh: "添加作品预览", en: "Preview New Work")
        case .update: return L10n.localized(zh: "更新作品预览", en: "Preview Update")
        case .alreadyInstalled: return L10n.localized(zh: "已安装相同版本", en: "Already Installed")
        }
    }

    private var confirmTitle: String {
        switch preview.action {
        case .install: return L10n.localized(zh: "确认添加", en: "Add Work")
        case .update: return L10n.localized(zh: "确认更新", en: "Update Work")
        case .alreadyInstalled: return L10n.localized(zh: "已安装", en: "Installed")
        }
    }

    private var footerNote: String {
        switch preview.action {
        case .install:
            return L10n.localized(zh: "预览不会写入面板；确认后保存，默认启用、概览与常驻关闭。",
                                  en: "Preview writes nothing. Confirming saves it enabled, with Overview and Pin off.")
        case .update:
            if preview.installedBefore?.withdrawn == true {
                return L10n.localized(zh: "旧版已撤回，无法回退。更新后保留设置，需手动启用。",
                                      en: "The old version was withdrawn. Settings stay. Enable the update manually.")
            }
            return L10n.localized(zh: "更新会保留本机设置与显示位置。更新失败仍能使用旧版。",
                                  en: "Updates keep your settings and placement. If the update fails, the old version stays available.")
        case .alreadyInstalled:
            return L10n.localized(zh: "内容一致，无需重复导入。", en: "Same content. No need to import again.")
        }
    }

    private var hero: some View {
        HStack(spacing: 10) {
            Image(systemName: manifest.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(manifest.kind.tint)
                .frame(width: 38, height: 38)
                .background(manifest.kind.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(manifest.displayName).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Text(manifest.author + " · " + manifest.kind.title)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let source = preview.sourceName {
                    Text(source).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                } else if preview.origin == .sample {
                    Text(L10n.localized(zh: "随应用分发的示例作品", en: "Sample bundled with X Nook"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Text("v" + manifest.version.description).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private var previewFace: some View {
        PluginPreviewCard(configuration: preview.installedBefore?.configuration
            ?? manifest.defaultConfiguration.resolved(kind: manifest.kind, now: .now)
            ?? PanelPluginConfiguration.sample(manifest.kind, now: .now),
            active: active, workID: manifest.id)
    }

    @ViewBuilder
    private var actionSummary: some View {
        switch preview.action {
        case .install:
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.localized(zh: "添加后默认使用以上默认配置，可随时点「设置」改成自己的城市、项目名或截止时间。",
                                    en: "Starts with the default configuration above. Choose Edit anytime to use your own cities, project name or deadline."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Text(manifest.displaySummary)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("pluginImportInstallNote")
        case .update(let existingVersion):
            VStack(alignment: .leading, spacing: 6) {
                Label(L10n.localized(zh: "版本 \(existingVersion) → \(manifest.version.description)",
                                     en: "Version \(existingVersion) → \(manifest.version.description)"),
                      systemImage: "arrow.up.circle")
                    .font(.callout.weight(.medium))
                let changes = preview.changeSummary()
                if changes.isEmpty {
                    Text(L10n.localized(zh: "展示信息与默认配置没有变化，仅更新版本号。当前本机设置保持不变。",
                                        en: "Display text and defaults are unchanged; only the version changed. Your local settings stay as they are."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L10n.localized(zh: "变化：", en: "Changes: ") + changes.joined(separator: L10n.pluginListSeparator))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if preview.originChanged, let previousOrigin = preview.installedBefore?.origin {
                    Text(L10n.localized(zh: "此更新来自\(preview.origin.badge)，确认后来源将从「\(previousOrigin.badge)」变为「\(preview.origin.badge)」。",
                                        en: "This update comes from \(preview.origin.badge); confirming changes its source from “\(previousOrigin.badge)” to “\(preview.origin.badge)”."))
                        .font(.caption.weight(.medium)).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !preview.addedCapabilities.isEmpty {
                    Text(L10n.localized(zh: "此更新新增能力声明：", en: "This update declares new capabilities: ")
                         + preview.addedCapabilities.map(\.title).joined(separator: L10n.pluginListSeparator))
                        .font(.caption.weight(.medium)).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(manifest.displaySummary)
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("pluginImportUpdateNote")
        case .alreadyInstalled(let version):
            Label(L10n.localized(zh: "该作品 \(version) 已安装，内容一致，无需重复导入。",
                                 en: "Version \(version) is already installed with identical content."),
                  systemImage: "checkmark.circle")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pluginImportAlreadyNote")
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "作品 ID", en: "Work ID"), value: manifest.id.rawValue, lineLimit: 2, expand: true)
                PluginMetaRow(label: L10n.localized(zh: "版本", en: "Version"), value: "v" + manifest.version.description, lineLimit: 2, expand: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "卡片类型", en: "Card type"), value: manifest.kind.title, lineLimit: 2, expand: true)
                PluginMetaRow(label: L10n.localized(zh: "最低兼容", en: "Minimum"), value: "X Nook " + manifest.minimumHostVersion.description, lineLimit: 2, expand: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                PluginMetaRow(label: L10n.localized(zh: "默认配置", en: "Defaults"),
                              value: manifest.defaultSummary, lineLimit: 2, expand: true)
                PluginMetaRow(label: L10n.localized(zh: "许可", en: "License"), value: manifest.license ?? L10n.localized(zh: "未声明", en: "Not declared"), lineLimit: 2, expand: true)
            }
            PluginMetaRow(label: L10n.localized(zh: "能力声明", en: "Capabilities"),
                          value: manifest.capabilities.map(\.title).joined(separator: L10n.pluginListSeparator))
        }
    }
}

struct StandalonePluginCenter: View {
    let store: PanelPluginStore
    var session: PanelPluginSession? = nil
    let onClose: () -> Void
    var body: some View {
        PanelPluginCenter(store: store, session: session) {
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
