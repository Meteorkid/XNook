import Observation
import SwiftUI
import UniformTypeIdentifiers

/// 创作者草稿：选择模板、填写说明与默认配置，实时校验并导出声明式作品文件。
/// 导出内容只包含清单字段，不携带本机设置或任何个人数据。
@Observable @MainActor
final class PanelPluginCreatorDraft {
    enum Template: String, CaseIterable, Identifiable {
        case clock, countdown

        var id: Self { self }
        var kind: PanelPluginKind { self == .clock ? .dualClock : .countdown }

        var title: String { kind.title }

        var detail: String {
            switch self {
            case .clock:
                return L10n.localized(zh: "预设两座城市，安装者可在安装后换成自己的城市。",
                                      en: "Preset two cities. People who install it can switch to their own.")
            case .countdown:
                return L10n.localized(zh: "预设项目名称与天数；安装时按安装时间换算截止时间，安装者可自行修改。",
                                      en: "Preset a name and day count. The deadline is calculated at install time and can be edited.")
            }
        }
    }

    var template: Template = .clock
    var idText = ""
    var name = ""
    var author = ""
    var summary = ""
    var versionText = "1.0.0"
    var icon = "globe"
    var license = "CC BY 4.0"
    var firstCity = "Europe/London"
    var secondCity = "Asia/Tokyo"
    var countdownTitle = "项目交付"
    var countdownDays = 7
    var showsExportReview = false
    var exportReviewFields: [(label: String, value: String)] = []
    var exportReviewError: String?

    /// 进入“导出前确认”，只读取并列出将写入文件的字段，不写出任何数据。
    @discardableResult
    func prepareExportReview() -> Bool {
        do {
            exportReviewFields = try exportedFields()
            exportReviewError = nil
            showsExportReview = true
            return true
        } catch {
            exportReviewError = error.localizedDescription
            return false
        }
    }

    func closeExportReview() {
        showsExportReview = false
        exportReviewError = nil
    }

    func select(_ template: Template) {
        guard self.template != template else { return }
        self.template = template
        icon = template.kind.icon
        switch template {
        case .clock:
            firstCity = "Europe/London"
            secondCity = "Asia/Tokyo"
        case .countdown:
            countdownTitle = "项目交付"
            countdownDays = 7
        }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func makeManifest() throws -> PanelPluginManifest {
        guard let id = PanelPluginWorkID(rawValue: trimmed(idText)) else {
            throw PanelPluginFileError.invalidIdentifier
        }
        guard let version = PanelPluginVersion(string: trimmed(versionText)) else {
            throw PanelPluginFileError.invalidVersion
        }
        let defaults: PanelPluginDefaultConfiguration = template == .clock
            ? .dualClock(first: firstCity, second: secondCity)
            : .countdown(title: trimmed(countdownTitle), days: countdownDays)
        let trimmedLicense = trimmed(license)
        let manifest = PanelPluginManifest(
            id: id, name: trimmed(name), version: version, author: trimmed(author), summary: trimmed(summary),
            icon: icon, kind: template.kind, category: template.kind.category,
            minimumHostVersion: PanelPluginHost.currentVersion,
            capabilities: template.kind.requiredCapabilities,
            license: trimmedLicense.isEmpty ? nil : trimmedLicense,
            defaultConfiguration: defaults)
        try manifest.validate()
        return manifest
    }

    var validationError: String? {
        do { _ = try makeManifest(); return nil } catch { return error.localizedDescription }
    }

    var isValid: Bool { validationError == nil }

    func previewConfiguration(now: Date) -> PanelPluginConfiguration {
        let defaults: PanelPluginDefaultConfiguration = template == .clock
            ? .dualClock(first: firstCity, second: secondCity)
            : .countdown(title: trimmed(countdownTitle), days: max(1, countdownDays))
        return defaults.resolved(kind: template.kind, now: now)
            ?? .sample(template.kind, now: now)
    }

    func encoded() throws -> Data {
        try makeManifest().encoded()
    }

    var suggestedFileName: String {
        let id = trimmed(idText)
        let base = id.isEmpty ? "xnook-work" : id
        return base + ".xnook-plugin"
    }

    /// 导出前展示给作者核对的实际字段，提醒不包含本机设置。
    func exportedFields() throws -> [(label: String, value: String)] {
        let manifest = try makeManifest()
        return [
            (L10n.localized(zh: "格式", en: "Format"), "\(manifest.format) v\(manifest.formatVersion)"),
            (L10n.localized(zh: "作品 ID", en: "Work ID"), manifest.id.rawValue),
            (L10n.localized(zh: "名称", en: "Name"), manifest.name),
            (L10n.localized(zh: "作者", en: "Author"), manifest.author),
            (L10n.localized(zh: "简介", en: "Summary"), manifest.summary),
            (L10n.localized(zh: "图标", en: "Icon"), manifest.icon),
            (L10n.localized(zh: "版本", en: "Version"), manifest.version.description),
            (L10n.localized(zh: "最低兼容版本", en: "Minimum X Nook"), manifest.minimumHostVersion.description),
            (L10n.localized(zh: "类型", en: "Card type"), manifest.kind.title),
            (L10n.localized(zh: "分类", en: "Category"), manifest.category.title),
            (L10n.localized(zh: "能力声明", en: "Capabilities"),
             manifest.capabilities.map(\.title).joined(separator: L10n.pluginListSeparator)),
            (L10n.localized(zh: "许可", en: "License"), manifest.license ?? "—"),
            (L10n.localized(zh: "默认配置", en: "Default configuration"),
             manifest.defaultConfiguration.summary(kind: manifest.kind))
        ]
    }
}

struct PanelPluginCreatorView: View {
    @Bindable var draft: PanelPluginCreatorDraft
    let active: Bool
    let onCancel: () -> Void
    let onExport: (Result<URL, Error>) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var showingExporter = false
    @State private var exportDocument: PanelPluginExportDocument?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if draft.showsExportReview {
                exportReview
            } else {
                editor
            }
        }
        .fileExporter(isPresented: $showingExporter, document: exportDocument, contentType: .json,
                      defaultFilename: draft.suggestedFileName) { result in
            onExport(result)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                if draft.showsExportReview {
                    draft.closeExportReview()
                } else {
                    onCancel()
                }
            } label: {
                Label(L10n.localized(zh: "返回", en: "Back"), systemImage: "chevron.left")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pluginCreatorBack")
            Text(draft.showsExportReview
                 ? L10n.localized(zh: "导出前确认", en: "Review Export")
                 : L10n.localized(zh: "创作作品", en: "Create Work"))
                .font(.headline)
            Spacer()
            Text(L10n.localized(zh: "不执行脚本 · 仅声明式配置", en: "No scripts · Declarative only"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(height: 40)
        .padding(.horizontal, 16)
    }

    private var editor: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text(L10n.localized(zh: "模板", en: "Template")).font(.caption).foregroundStyle(.secondary)
                        Picker(L10n.localized(zh: "模板", en: "Template"), selection: Binding(
                            get: { draft.template },
                            set: { draft.select($0) }
                        )) {
                            ForEach(PanelPluginCreatorDraft.Template.allCases) { template in
                                Text(template.title).tag(template)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityIdentifier("pluginCreatorTemplate")
                    }
                    Text(draft.template.detail)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    PluginTimeline(active: active) { now in
                        PanelPluginFace(configuration: draft.previewConfiguration(now: now), now: now)
                    }
                    .frame(height: 52)
                    .padding(.horizontal, 14)
                    .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
                    .expandedPanelDebugFrame(id: "pluginCreatorPreview")
                    form
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .expandedPanelDebugFrame(id: "pluginCreatorForm")
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                status
                Spacer()
                Button(L10n.localized(zh: "取消", en: "Cancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("pluginCreatorCancel")
                Button(L10n.localized(zh: "导出作品文件…", en: "Export Work File…")) {
                    draft.prepareExportReview()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!draft.isValid)
                .accessibilityIdentifier("pluginCreatorExport")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .expandedPanelDebugFrame(id: "pluginCreatorFooter")
        }
    }

    private var status: some View {
        Group {
            if let error = draft.validationError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption)
                    .accessibilityIdentifier("pluginCreatorStatus")
            } else {
                Label(L10n.localized(zh: "校验通过，可导出", en: "Validated"), systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                    .font(.caption)
                    .accessibilityIdentifier("pluginCreatorStatus")
            }
        }
    }

    private var form: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                formLabel(L10n.localized(zh: "作品 ID", en: "Work ID"))
                VStack(alignment: .leading, spacing: 2) {
                    TextField("yourname.work-name", text: $draft.idText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("pluginCreatorId")
                    Text(L10n.localized(zh: "至少两段，小写字母开头，如 alice.team-clocks；xnook. 保留。",
                                        en: "At least two lowercase parts, e.g. alice.team-clocks. “xnook.” is reserved."))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            GridRow {
                formLabel(L10n.localized(zh: "名称", en: "Name"))
                TextField(L10n.localized(zh: "展示给用户的名称", en: "Shown to users"), text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("pluginCreatorName")
            }
            GridRow {
                formLabel(L10n.localized(zh: "作者", en: "Author"))
                TextField(L10n.localized(zh: "你的名字或团队", en: "Your name or team"), text: $draft.author)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("pluginCreatorAuthor")
            }
            GridRow {
                formLabel(L10n.localized(zh: "简介", en: "Summary"))
                TextField(L10n.localized(zh: "一两句话说明用途", en: "One or two sentences about what it shows"), text: $draft.summary)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("pluginCreatorSummary")
            }
            GridRow {
                formLabel(L10n.localized(zh: "图标", en: "Icon"))
                Picker(L10n.localized(zh: "图标", en: "Icon"), selection: $draft.icon) {
                    ForEach(draft.template.kind.allowedIcons, id: \.self) { symbol in
                        Label(symbol, systemImage: symbol).tag(symbol)
                    }
                }
                .labelsHidden()
                .frame(width: 190, alignment: .leading)
                .accessibilityIdentifier("pluginCreatorIcon")
            }
            GridRow {
                formLabel(L10n.localized(zh: "版本", en: "Version"))
                TextField("1.0.0", text: $draft.versionText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120, alignment: .leading)
                    .accessibilityIdentifier("pluginCreatorVersion")
            }
            GridRow {
                formLabel(L10n.localized(zh: "许可", en: "License"))
                TextField("CC BY 4.0", text: $draft.license)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190, alignment: .leading)
                    .accessibilityIdentifier("pluginCreatorLicense")
            }
            GridRow {
                formLabel(L10n.localized(zh: "默认配置", en: "Defaults"))
                if draft.template == .clock {
                    HStack(alignment: .bottom, spacing: 10) {
                        ClockCityButton(title: L10n.localized(zh: "第一座城市", en: "First city"),
                                        selection: $draft.firstCity)
                            .accessibilityIdentifier("pluginCreatorFirstCity")
                        Image(systemName: "arrow.left.arrow.right").font(.caption).foregroundStyle(.secondary)
                        ClockCityButton(title: L10n.localized(zh: "第二座城市", en: "Second city"),
                                        selection: $draft.secondCity)
                            .accessibilityIdentifier("pluginCreatorSecondCity")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            TextField(L10n.localized(zh: "默认项目名", en: "Default project name"), text: $draft.countdownTitle)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 180)
                                .accessibilityIdentifier("pluginCreatorCountdownTitle")
                            Stepper(value: $draft.countdownDays, in: 1...3650) {
                                Text(L10n.localized(zh: "\(draft.countdownDays) 天后", en: "In \(draft.countdownDays) days"))
                                    .monospacedDigit()
                            }
                            .accessibilityIdentifier("pluginCreatorCountdownDays")
                        }
                        HStack(spacing: 6) {
                            ForEach([7, 14, 30, 90], id: \.self) { days in
                                Button(L10n.localized(zh: "\(days) 天", en: "\(days)d")) {
                                    draft.countdownDays = days
                                }
                                .controlSize(.mini)
                            }
                        }
                    }
                }
            }
            GridRow {
                formLabel(L10n.localized(zh: "能力声明", en: "Capabilities"))
                Text(draft.template.kind.requiredCapabilities.map(\.title).joined(separator: L10n.pluginListSeparator))
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("pluginCreatorCapabilities")
            }
            GridRow {
                formLabel(L10n.localized(zh: "最低兼容", en: "Minimum"))
                Text("X Nook " + PanelPluginHost.currentVersion.description)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func formLabel(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    private var exportReview: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.localized(zh: "文件只包含以下字段：",
                                        en: "The file contains only these fields:"))
                        .font(.caption).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(draft.exportReviewFields.enumerated()), id: \.offset) { _, field in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(field.label).font(.caption).foregroundStyle(.secondary)
                                    .frame(width: 112, alignment: .leading)
                                Text(field.value).font(.caption)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
                    .expandedPanelDebugFrame(id: "pluginExportReviewFields")
                    Label(L10n.localized(zh: "不包含本机设置（城市、项目名、截止时间）、布局、笔记、任务、文件或账号信息。作者与简介仅作展示，不会获得官方标记。",
                                         en: "Your local settings (cities, project names, deadlines), layouts, notes, tasks, files and accounts are not included. Author and summary are display text only and do not grant an official badge."),
                          systemImage: "lock")
                        .font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let exportReviewError = draft.exportReviewError {
                        Text(exportReviewError).font(.caption).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("pluginExportError")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Text(L10n.localized(zh: "保存为 .xnook-plugin.json 即可分享", en: "Saved as .xnook-plugin.json to share"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.localized(zh: "返回修改", en: "Back to Edit")) {
                    draft.closeExportReview()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("pluginExportEdit")
                Button(L10n.localized(zh: "选择保存位置…", en: "Choose Location…")) {
                    do {
                        let data = try draft.encoded()
                        draft.exportReviewError = nil
                        exportDocument = PanelPluginExportDocument(data: data)
                        showingExporter = true
                    } catch {
                        draft.exportReviewError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("pluginExportConfirm")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .expandedPanelDebugFrame(id: "pluginCreatorFooter")
        }
    }
}

struct PanelPluginExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}