import SwiftUI
import UniformTypeIdentifiers

extension PanelLayoutConfiguration {
    var layoutHeightDescription: String {
        guard fitsContent ?? hasStandardPlacement else {
            return L10n.localized(zh: "固定高度", en: "Fixed height")
        }
        if PanelGridGeometry.mayRequireFixedHeight(self) {
            return L10n.localized(zh: "组件错行时固定高度", en: "Fixed height when staggered")
        }
        return L10n.localized(zh: "自动高度", en: "Automatic height")
    }

    func willRevealHistory(comparedTo current: Self) -> Bool {
        visibleItems.contains { $0.id == .recentTasks } && !current.visibleItems.contains { $0.id == .recentTasks }
    }
}

struct LayoutHistoryNotice: View {
    var body: some View {
        Label(L10n.localized(zh: "应用后将显示原本隐藏的「最近任务」。",
                             en: "Applying this layout will reveal your hidden Recent Tasks."),
              systemImage: "eye")
            .font(.caption.weight(.medium))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("panelLayoutHistoryNotice")
    }
}

struct PanelLayoutGalleryView: View {
    @Environment(\.colorScheme) private var scheme
    let session: PanelLayoutLibrarySession
    let store: PanelLayoutProfileStore
    @State private var packages: [PanelLayoutPackage] = []
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.localized(zh: "离线精选 · 点开预览，加入方案库后再应用。",
                                    en: "Offline picks · Preview a layout, add it to your library, then apply."))
                    .font(.callout).foregroundStyle(.secondary)
                if failed {
                    Text(LayoutPackageError.galleryUnavailable.localizedDescription)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 214), spacing: 12)], spacing: 12) {
                    ForEach(packages, id: \.configuration.signature) { package in
                        card(package)
                    }
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            do { packages = try PanelLayoutGallery.load() }
            catch { failed = true }
        }
        .accessibilityIdentifier("panelLayoutGallery")
    }

    private func card(_ package: PanelLayoutPackage) -> some View {
        let added = store.matchingProfile(for: package.configuration) != nil
        return Button {
            session.showPreview(package, fromFile: false, store: store)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                PanelLayoutThumbnail(configuration: package.configuration, width: 188, height: 64, detailed: true)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    Text(package.displayName).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    if added {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            .accessibilityLabel(L10n.localized(zh: "已加入", en: "In Library"))
                    }
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                Text(package.displaySummary)
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("layoutGalleryItem-" + package.name)
        .accessibilityHint(L10n.localized(zh: "预览布局", en: "Preview layout"))
        .expandedPanelDebugFrame(id: "layoutGalleryItem-" + package.name)
    }
}

struct PanelLayoutPreview: View {
    let package: PanelLayoutPackage
    let fromFile: Bool
    let current: PanelLayoutConfiguration
    @Bindable var session: PanelLayoutLibrarySession
    let store: PanelLayoutProfileStore

    var body: some View {
        let layout = package.configuration
        let saved = store.matchingProfile(for: layout)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PanelLayoutThumbnail(configuration: layout, width: 320, height: 96, detailed: true)
                    .frame(maxWidth: .infinity)
                    .expandedPanelDebugFrame(id: "layoutPackageDiagram")
                Text(package.displayName).font(.title3.bold())
                Text(attribution).font(.caption).foregroundStyle(.secondary)
                if !package.displaySummary.isEmpty { Text(package.displaySummary).font(.callout) }
                Text(moduleDescription).font(.callout.weight(.medium))
                if layout.willRevealHistory(comparedTo: current) { LayoutHistoryNotice() }
                if let saved {
                    Text(L10n.localized(zh: "方案库里已有相同布局「\(saved.name)」，可直接选用。",
                                        en: "Already saved as “\(saved.name)”. Select it without adding a copy."))
                        .font(.callout)
                } else {
                    HStack {
                        Text(L10n.localized(zh: "保存为", en: "Save as"))
                        TextField(L10n.localized(zh: "布局名称", en: "Layout name"), text: $session.importName)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityIdentifier("panelLayoutImportName")
                    }
                }
                if let error = store.loadError { Text(error).font(.caption).foregroundStyle(.red) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .frame(maxHeight: .infinity)
        Divider()
        HStack {
            Text(L10n.localized(zh: "加入不会更改当前面板。", en: "Adding leaves your panel unchanged."))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(saved == nil ? L10n.localized(zh: "加入方案库", en: "Add to Library")
                   : L10n.localized(zh: "在库中选中", en: "Select in Library")) {
                session.addPreview(store: store, selecting: saved)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!store.canEdit)
            .accessibilityIdentifier("panelLayoutAdd")
        }
        .padding(16)
        .expandedPanelDebugFrame(id: "layoutPackageFooter")
    }

    private var attribution: String {
        let source = fromFile ? L10n.localized(zh: "本地文件", en: "Local file")
                              : L10n.localized(zh: "内置精选", en: "Included")
        return [source, package.author, "v\(package.revision)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var moduleDescription: String {
        let layout = package.configuration
        let names = layout.visibleItems.map(\.id.localizedName)
        guard !names.isEmpty else {
            return L10n.localized(zh: "应用后会隐藏所有组件。", en: "This layout hides every module.")
        }
        return names.joined(separator: L10n.isChinese ? "、" : ", ") + " · " + layout.layoutHeightDescription
    }
}

struct PanelLayoutShareView: View {
    @State var package: PanelLayoutPackage
    let onExport: () -> Void
    @State private var document: LayoutDocument?
    @State private var exporting = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    PanelLayoutThumbnail(configuration: package.configuration, width: 144, height: 72, detailed: true)
                    Text(L10n.localized(zh: "只导出组件排列和你在这里填写的信息。不会包含日程、笔记、任务内容或文件。",
                                        en: "Shares only the arrangement and fields below. Calendar events, notes, tasks and files stay private."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        Text(L10n.localized(zh: "名称", en: "Name"))
                        TextField(L10n.localized(zh: "最多 40 字", en: "Up to 40 characters"), text: $package.name)
                            .accessibilityIdentifier("layoutShareName")
                    }
                    GridRow {
                        Text(L10n.localized(zh: "作者", en: "Author"))
                        TextField(L10n.localized(zh: "选填，最多 40 字", en: "Optional, up to 40 characters"), text: $package.author)
                    }
                    GridRow {
                        Text(L10n.localized(zh: "简介", en: "Description"))
                        TextField(L10n.localized(zh: "选填，写下适用场景，最多 140 字", en: "Optional, describe a use case in up to 140 characters"),
                                  text: $package.summary, axis: .vertical)
                            .lineLimit(2...4)
                    }
                    GridRow {
                        Text(L10n.localized(zh: "版本", en: "Revision"))
                        Stepper("v\(package.revision)", value: $package.revision, in: 1...9999)
                    }
                }
                .textFieldStyle(.roundedBorder)
                if let errorMessage { Text(errorMessage).font(.caption).foregroundStyle(.red) }
            }
            .padding(16)
        }
        .frame(maxHeight: .infinity)
        Divider()
        HStack {
            Text(L10n.localized(zh: "保存到本机，之后可自行分享文件。", en: "Save a local file to share later."))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(L10n.localized(zh: "导出 JSON…", en: "Export JSON…")) {
                do {
                    package.name = package.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    package.author = package.author.trimmingCharacters(in: .whitespacesAndNewlines)
                    package.summary = package.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                    document = LayoutDocument(data: try package.encoded())
                    errorMessage = nil
                    exporting = true
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("panelLayoutExport")
        }
        .padding(16)
        .expandedPanelDebugFrame(id: "layoutShareFooter")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "XNook-\(package.name.replacingOccurrences(of: "/", with: "-")).json") { result in
            switch result {
            case .success: onExport()
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }
}

private struct LayoutDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw LayoutPackageError.invalidFile }
        self.data = try PanelLayoutPackage.decode(data).encoded()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
