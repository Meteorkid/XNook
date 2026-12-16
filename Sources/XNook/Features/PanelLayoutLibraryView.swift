import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class PanelLayoutLibrarySession: Identifiable {
    let id = UUID()
    let baseSignature: String
    enum Section: Hashable { case library, gallery, plugins }
    enum Detail {
        case preview(PanelLayoutPackage, fromFile: Bool)
        case share(PanelLayoutPackage)
    }

    enum Selection: Equatable {
        case template(PanelLayoutTemplate)
        case saved(UUID)
    }

    enum PendingAction {
        case apply(PanelLayoutConfiguration)
        case update(SavedPanelLayout)
        case delete(SavedPanelLayout)
    }

    var selection: Selection = .template(.standard)
    var section: Section = .library
    var detail: Detail?
    var importName = ""
    var isImporting = false
    var pendingAction: PendingAction?
    var renamingID: UUID?
    var renameText = ""
    var errorMessage: String?
    var statusMessage: String?

    init(currentLayout: PanelLayoutConfiguration, store: PanelLayoutProfileStore, startInGallery: Bool = false) {
        baseSignature = currentLayout.signature
        section = startInGallery ? .gallery : .library
        if let profile = store.matchingProfile(for: currentLayout) {
            selection = .saved(profile.id)
        } else if let template = PanelLayoutTemplate.allCases.first(where: { $0.configuration == currentLayout }) {
            selection = .template(template)
        }
    }

    func showPreview(_ package: PanelLayoutPackage, fromFile: Bool, store: PanelLayoutProfileStore) {
        store.reload()
        importName = store.suggestedName(for: package.displayName)
        errorMessage = nil
        statusMessage = nil
        detail = .preview(package, fromFile: fromFile)
    }

    func importFile(_ url: URL, store: PanelLayoutProfileStore) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let package = try await Task.detached(priority: .userInitiated) {
                try PanelLayoutPackage.read(from: url)
            }.value
            showPreview(package, fromFile: true, store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addPreview(store: PanelLayoutProfileStore, selecting existing: SavedPanelLayout? = nil) {
        guard case .preview(let package, _) = detail else { return }
        do {
            let profile = try store.addSharedLayout(package.configuration, name: importName, selecting: existing)
            selection = .saved(profile.id)
            section = .library
            detail = nil
            errorMessage = nil
            statusMessage = L10n.localized(zh: "已选中「\(profile.name)」，面板尚未更改。",
                                           en: "Selected “\(profile.name)”. Your panel is unchanged.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func beginShare(_ layout: PanelLayoutConfiguration, name: String) {
        errorMessage = nil
        statusMessage = nil
        detail = .share(PanelLayoutPackage(name: name, configuration: layout))
    }

    func selectedLayout(in store: PanelLayoutProfileStore) -> (name: String, configuration: PanelLayoutConfiguration)? {
        switch selection {
        case .saved(let id): return store.profiles.first { $0.id == id }.map { ($0.name, $0.configuration) }
        case .template(let template): return (template.localizedName, template.configuration)
        }
    }

    func configuration(in store: PanelLayoutProfileStore) -> PanelLayoutConfiguration? {
        selectedLayout(in: store)?.configuration
    }

    func requestApply(store: PanelLayoutProfileStore, currentLayout: PanelLayoutConfiguration,
                      hasUnsavedChanges: Bool, onApply: (PanelLayoutConfiguration) throws -> Void,
                      onClose: () -> Void) {
        guard let configuration = configuration(in: store) else {
            errorMessage = PanelLayoutProfileError.notFound.localizedDescription
            return
        }
        if hasUnsavedChanges && configuration.signature != currentLayout.signature {
            pendingAction = .apply(configuration)
        } else {
            apply(configuration, store: store, onApply: onApply, onClose: onClose)
        }
    }

    func confirmPendingAction(_ confirmedAction: PendingAction? = nil,
                              store: PanelLayoutProfileStore, currentLayout: PanelLayoutConfiguration,
                              onApply: (PanelLayoutConfiguration) throws -> Void, onClose: () -> Void) {
        guard let action = confirmedAction ?? pendingAction else { return }
        pendingAction = nil
        do {
            switch action {
            case .apply(let configuration):
                apply(configuration, store: store, onApply: onApply, onClose: onClose)
                return
            case .update(let profile):
                try store.update(id: profile.id, configuration: currentLayout, expecting: profile)
            case .delete(let profile):
                try store.delete(id: profile.id, expecting: profile)
                if selection == .saved(profile.id) {
                    selection = .template(.standard)
                    statusMessage = nil
                }
                if renamingID == profile.id { renamingID = nil }
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveCurrent(_ configuration: PanelLayoutConfiguration, store: PanelLayoutProfileStore) {
        do {
            let profile = try store.saveNew(configuration: configuration)
            selection = .saved(profile.id)
            errorMessage = nil
            statusMessage = L10n.localized(zh: "已另存为「\(profile.name)」", en: "Saved as “\(profile.name)”")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func beginRename(_ profile: SavedPanelLayout) {
        renamingID = profile.id
        renameText = profile.name
        errorMessage = nil
        statusMessage = nil
    }

    func saveRename(store: PanelLayoutProfileStore) {
        guard let id = renamingID else { return }
        do {
            try store.rename(id: id, name: renameText)
            renamingID = nil
            errorMessage = nil
        } catch {
            // 保留编辑框和输入，让用户直接修正名称后重试。
            errorMessage = error.localizedDescription
        }
    }

    private func apply(_ configuration: PanelLayoutConfiguration, store: PanelLayoutProfileStore,
                       onApply: (PanelLayoutConfiguration) throws -> Void, onClose: () -> Void) {
        // 草稿二次确认期间也可能有另一窗口更新或删除方案。
        if case .saved = selection {
            store.reload()
            guard store.canEdit, self.configuration(in: store)?.signature == configuration.signature else {
                errorMessage = store.loadError ?? PanelLayoutProfileError.changed.localizedDescription
                return
            }
        }
        do {
            try onApply(configuration)
            errorMessage = nil
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct PanelLayoutLibraryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var store: PanelLayoutProfileStore
    let currentLayout: PanelLayoutConfiguration
    let isEditing: Bool
    let hasUnsavedChanges: Bool
    let onApply: (PanelLayoutConfiguration) throws -> Void
    let onClose: () -> Void
    @State private var session: PanelLayoutLibrarySession
    private let plugins: PanelPluginStore?
    @State private var showsImporter = false

    init(store: PanelLayoutProfileStore, currentLayout: PanelLayoutConfiguration,
         isEditing: Bool = false, hasUnsavedChanges: Bool = false, session: PanelLayoutLibrarySession? = nil,
         plugins: PanelPluginStore? = nil,
         onApply: @escaping (PanelLayoutConfiguration) throws -> Void, onClose: @escaping () -> Void) {
        self.store = store
        self.currentLayout = currentLayout
        self.isEditing = isEditing
        self.hasUnsavedChanges = hasUnsavedChanges
        self.onApply = onApply
        self.onClose = onClose
        _session = State(initialValue: session ?? PanelLayoutLibrarySession(currentLayout: currentLayout, store: store))
        self.plugins = plugins
    }

    @ViewBuilder var body: some View {
        if session.section == .plugins, let plugins {
            PanelPluginCenter(store: plugins) { header }
        } else {
            layouts
        }
    }

    private var layouts: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch session.detail {
            case .preview(let package, let fromFile):
                PanelLayoutPreview(package: package, fromFile: fromFile, current: currentLayout,
                                   session: session, store: store)
            case .share(let package):
                PanelLayoutShareView(package: package) {
                    session.detail = nil
                    session.statusMessage = L10n.localized(zh: "已导出布局文件。", en: "Layout exported.")
                }
            case nil:
                if session.section == .gallery {
                    PanelLayoutGalleryView(session: session, store: store)
                } else {
                    library
                    Divider()
                    footer
                }
            }
            if let error = session.errorMessage {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .accessibilityIdentifier("panelLayoutLibraryError")
            }
        }
        .frame(width: 520, height: 440)
        .background(IslandStyle.surface(for: colorScheme))
        .foregroundStyle(.primary)
        .controlSize(.small)
        .accessibilityIdentifier("panelLayoutLibrary")
        .expandedPanelDebugFrame(id: "panelLayoutLibrary")
        .disabled(session.isImporting)
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): Task { await session.importFile(url, store: store) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { session.errorMessage = error.localizedDescription }
            }
        }
        .alert(confirmationTitle, isPresented: Binding(
            get: { session.pendingAction != nil },
            set: { if !$0 { session.pendingAction = nil } }
        ), presenting: session.pendingAction) { action in
            Button(L10n.localized(zh: "取消", en: "Cancel"), role: .cancel) { session.pendingAction = nil }
            Button(confirmationButton, role: .destructive) {
                session.confirmPendingAction(action, store: store, currentLayout: currentLayout,
                                             onApply: onApply, onClose: onClose)
            }
        } message: { _ in
            Text(confirmationMessage)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let detail = session.detail {
                Button {
                    session.detail = nil
                    session.errorMessage = nil
                } label: {
                    Label(L10n.back, systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("layoutDetailBack")
                switch detail {
                case .preview: Text(L10n.localized(zh: "预览布局", en: "Preview Layout")).bold()
                case .share: Text(L10n.localized(zh: "分享布局", en: "Share Layout")).bold()
                }
                Spacer()
            } else {
                Picker(L10n.localized(zh: "布局方案", en: "Layouts"), selection: $session.section) {
                    Text(L10n.localized(zh: "方案库", en: "Library")).tag(PanelLayoutLibrarySession.Section.library)
                    Text(L10n.localized(zh: "布局集市", en: "Gallery")).tag(PanelLayoutLibrarySession.Section.gallery)
                    if plugins != nil {
                        Text(L10n.pluginMarket).tag(PanelLayoutLibrarySession.Section.plugins)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 230, alignment: .leading)
                .disabled(session.renamingID != nil)
                .onChange(of: session.section) { _, _ in
                    session.statusMessage = nil
                    session.errorMessage = nil
                }
                Spacer(minLength: 0)
                if session.isImporting {
                    ProgressView().controlSize(.small)
                } else if session.section != .plugins {
                    Button {
                        session.errorMessage = nil
                        session.statusMessage = nil
                        showsImporter = true
                    } label: {
                        Label(L10n.localized(zh: "导入…", en: "Import…"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(session.renamingID != nil)
                    .accessibilityIdentifier("panelLayoutImport")
                }
                if session.section == .library { shareMenu }
            }
            Button(action: onClose) { Image(systemName: "xmark").frame(width: 24, height: 24) }
                .buttonStyle(.plain)
                .accessibilityLabel(session.section == .plugins
                    ? L10n.localized(zh: "关闭插件集市", en: "Close Plug-ins")
                    : L10n.localized(zh: "关闭布局方案", en: "Close Layout Library"))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .expandedPanelDebugFrame(id: "panelLayoutLibraryHeader")
    }

    private var shareMenu: some View {
        Menu {
            Button(isEditing ? L10n.localized(zh: "导出当前草稿", en: "Export Draft")
                   : L10n.localized(zh: "导出当前布局", en: "Export Current Layout")) {
                session.beginShare(currentLayout, name: L10n.localized(zh: "我的布局", en: "My Layout"))
            }
            if let selected = session.selectedLayout(in: store) {
                Button(L10n.localized(zh: "导出所选方案「\(selected.name)」", en: "Export “\(selected.name)”")) {
                    session.beginShare(selected.configuration, name: selected.name)
                }
            }
        } label: {
            Label(L10n.localized(zh: "分享", en: "Share"), systemImage: "square.and.arrow.up")
        }
        .fixedSize()
        .disabled(session.renamingID != nil)
        .accessibilityIdentifier("panelLayoutShare")
    }

    private var library: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle(L10n.localized(zh: "内置布局", en: "Built-in Layouts"))
                        .id("panelLayoutBuiltIns")
                    ForEach(PanelLayoutTemplate.allCases) { template in
                        layoutRow(selection: .template(template), name: template.localizedName,
                                  summary: template.summary, configuration: template.configuration,
                                  identifier: template.rawValue)
                    }
                    sectionTitle(L10n.localized(zh: "我的布局", en: "My Layouts"))
                        .padding(.top, 8)
                    if store.profiles.isEmpty {
                        Text(L10n.localized(zh: "另存当前布局，或从布局集市加入方案。",
                                            en: "Save your current layout or add one from the gallery."))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 8)
                    }
                    ForEach(store.profiles) { profile in
                        layoutRow(selection: .saved(profile.id), name: profile.name,
                                  summary: profileSummary(profile),
                                  configuration: profile.configuration, identifier: profile.id.uuidString,
                                  profile: profile)
                        .id(profile.id)
                    }
                }
                .padding(16)
            }
            .onChange(of: session.selection, initial: true) { previous, selection in
                if case .saved(let id) = selection {
                    proxy.scrollTo(id, anchor: .center)
                } else if case .saved(let id) = previous, !store.profiles.contains(where: { $0.id == id }) {
                    proxy.scrollTo("panelLayoutBuiltIns", anchor: .top)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .expandedPanelDebugFrame(id: "panelLayoutLibraryScroll")
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func profileSummary(_ profile: SavedPanelLayout) -> String {
        let count = profile.configuration.visibleItems.count
        return L10n.localized(zh: "\(count) 个组件", en: "\(count) modules") + " · " + profile.configuration.layoutHeightDescription
    }

    private func layoutRow(selection: PanelLayoutLibrarySession.Selection, name: String, summary: String,
                           configuration: PanelLayoutConfiguration, identifier: String,
                           profile: SavedPanelLayout? = nil) -> some View {
        let selected = session.selection == selection
        return HStack(spacing: 0) {
            Button {
                session.selection = selection
                session.errorMessage = nil
                session.statusMessage = nil
            } label: {
                HStack(spacing: 12) {
                    PanelLayoutThumbnail(configuration: configuration)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(name).font(.system(size: 12, weight: .semibold))
                                .lineLimit(1).truncationMode(.tail)
                            if configuration.signature == currentLayout.signature {
                                Text(L10n.localized(zh: "当前", en: "Current"))
                                    .font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                        Text(summary).font(.system(size: 10)).foregroundStyle(.secondary)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14)).foregroundStyle(selected ? Color.primary : Color.secondary.opacity(0.5))
                }
                .padding(10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue(selected ? L10n.localized(zh: "已选中", en: "Selected") : "")
            .accessibilityIdentifier("panelLayoutLibrarySelect-" + identifier)
            if let profile {
                Menu {
                    Button(L10n.localized(zh: "重命名", en: "Rename")) { session.beginRename(profile) }
                    Button(L10n.localized(zh: "用当前布局更新", en: "Update with Current Layout")) {
                        session.pendingAction = .update(profile)
                    }
                    Divider()
                    Button(L10n.localized(zh: "删除", en: "Delete"), role: .destructive) {
                        session.pendingAction = .delete(profile)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 24).padding(.trailing, 8)
                .disabled(!store.canEdit)
                .accessibilityLabel(L10n.localized(zh: "管理 \(profile.name)", en: "Manage \(profile.name)"))
            }
        }
        .background(IslandStyle.cardRest(for: colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(selected ? 0.6 : 0.08), lineWidth: 1))
        .expandedPanelDebugFrame(id: "panelLayoutLibraryRow-" + identifier)
    }

    private var footer: some View {
        let selected = session.configuration(in: store)
        return VStack(alignment: .leading, spacing: 8) {
            if let error = store.loadError, session.errorMessage == nil {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("panelLayoutLibraryError")
            }
            if session.renamingID != nil {
                HStack(spacing: 8) {
                    TextField(L10n.localized(zh: "布局名称", en: "Layout name"), text: $session.renameText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { session.saveRename(store: store) }
                        .accessibilityIdentifier("panelLayoutLibraryRename")
                    Button(L10n.localized(zh: "取消", en: "Cancel")) { session.renamingID = nil }
                    Button(L10n.localized(zh: "保存名称", en: "Save Name")) { session.saveRename(store: store) }
                        .disabled(!store.canEdit)
                }
            } else {
                Text(session.statusMessage ?? (isEditing
                     ? L10n.localized(zh: "载入后可继续调整，保存编辑后生效。", en: "Keep adjusting after loading. Save your edits to apply them.")
                     : L10n.localized(zh: "选择方案，再应用到当前面板。", en: "Select a layout, then apply it to this panel.")))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if selected?.willRevealHistory(comparedTo: currentLayout) == true {
                    LayoutHistoryNotice()
                } else if selected?.fitsContent == true {
                    Text(L10n.localized(zh: "按内容适配高度。组件跨行错开或手动调整尺寸时保留固定高度。",
                                        en: "Height fits content unless modules are staggered or manually resized."))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button(L10n.localized(zh: "另存当前布局", en: "Save Current Layout")) {
                        session.saveCurrent(currentLayout, store: store)
                    }
                    .disabled(!store.canEdit)
                    .accessibilityIdentifier("panelLayoutLibrarySaveCurrent")
                    Spacer(minLength: 8)
                    Button(isEditing
                           ? L10n.localized(zh: "载入编辑草稿", en: "Load into Draft")
                           : L10n.localized(zh: "应用布局", en: "Apply Layout")) {
                        session.requestApply(store: store, currentLayout: currentLayout,
                                             hasUnsavedChanges: isEditing && hasUnsavedChanges,
                                             onApply: onApply, onClose: onClose)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected == nil)
                    .accessibilityIdentifier("panelLayoutLibraryApply")
                }
            }
        }
        .padding(16)
        .expandedPanelDebugFrame(id: "panelLayoutLibraryFooter")
    }

    private var confirmationTitle: String {
        switch session.pendingAction {
        case .apply: return L10n.localized(zh: "替换未保存的草稿？", en: "Replace Unsaved Draft?")
        case .update: return L10n.localized(zh: "更新这套布局方案？", en: "Update This Layout?")
        case .delete: return L10n.localized(zh: "删除这套布局方案？", en: "Delete This Layout?")
        case nil: return ""
        }
    }

    private var confirmationButton: String {
        switch session.pendingAction {
        case .apply: return L10n.localized(zh: "丢弃草稿并载入", en: "Discard and Load")
        case .update: return L10n.localized(zh: "更新方案", en: "Update Layout")
        case .delete: return L10n.localized(zh: "删除方案", en: "Delete Layout")
        case nil: return ""
        }
    }

    private var confirmationMessage: String {
        switch session.pendingAction {
        case .apply:
            return L10n.localized(zh: "尚未保存的布局调整将被所选方案替换。载入后仍需保存编辑。",
                                  en: "The selected layout will replace your unsaved adjustments. Save your edits after loading.")
        case .update:
            return L10n.localized(zh: "方案中原有的组件位置和尺寸将被当前布局覆盖。",
                                  en: "The current layout will replace the positions and sizes saved in this layout.")
        case .delete:
            return L10n.localized(zh: "这套方案将从我的布局中移除，当前面板布局不会改变。",
                                  en: "This layout will be removed from My Layouts. Your current panel will stay as it is.")
        case nil: return ""
        }
    }
}

struct PanelLayoutThumbnail: View {
    let configuration: PanelLayoutConfiguration
    var width: CGFloat = 112
    var height: CGFloat = 56
    var detailed = false

    private func tint(_ module: PanelModuleID) -> Color {
        guard detailed else { return .primary }
        switch module {
        case .media: return .pink
        case .calendar: return .blue
        case .notes: return .orange
        case .tray: return .green
        case .currentTask: return .teal
        case .recentTasks: return .secondary
        }
    }

    var body: some View {
        let visible = configuration.visibleItems
        let rows = max(4, visible.map { $0.row + $0.rows }.max() ?? 4)
        let signature = configuration.signature
        ZStack(alignment: .topLeading) {
            if !detailed || visible.isEmpty {
                ForEach(0..<PanelLayoutConfiguration.columnCount, id: \.self) { column in
                    Rectangle().fill(Color.primary.opacity(0.035))
                        .frame(width: width / 12 - 1, height: height)
                        .offset(x: CGFloat(column) * width / 12)
                }
            }
            ForEach(visible) { item in
                let itemWidth = CGFloat(item.columns) * width / 12 - 2
                let itemHeight = CGFloat(item.rows) * height / CGFloat(rows) - 2
                RoundedRectangle(cornerRadius: detailed ? 6 : 3).fill(tint(item.id).opacity(0.15))
                    .overlay {
                        if itemHeight >= 10 {
                            VStack(spacing: 4) {
                                Image(systemName: item.id.icon)
                                    .font(.system(size: min(detailed ? 16 : 11, itemHeight - 4)))
                                    .foregroundStyle(detailed ? tint(item.id) : .secondary)
                                if detailed && width >= 260 && itemHeight >= 39 && itemWidth > 75 {
                                    Text(item.id.localizedName).font(.caption.weight(.medium)).lineLimit(1)
                                }
                            }
                        }
                    }
                    .frame(width: itemWidth, height: max(1, itemHeight))
                    .expandedPanelDebugFrame(id: "thumbItem-\(signature)-\(item.id.rawValue)")
                    .offset(x: CGFloat(item.column) * width / 12 + 1,
                            y: CGFloat(item.row) * height / CGFloat(rows) + 1)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .expandedPanelDebugFrame(id: "thumb-\(signature)")
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
