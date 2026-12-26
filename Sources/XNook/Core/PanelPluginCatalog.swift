import Foundation

/// 发现页的一项：内置作品、随应用分发的示例，或用户本地导入的作品。
struct PanelPluginCatalogEntry: Identifiable, Equatable {
    let manifest: PanelPluginManifest
    let origin: PanelPluginOrigin
    var id: PanelPluginWorkID { manifest.id }
}

/// 官方目录只引用宿主已登记的 ID。目录随签名应用交付，导入文件和订阅源不能注册官方身份。
struct OfficialPluginCatalog {
    struct Work: Decodable {
        let id: PanelPluginWorkID
        let subtitle: String
        let subtitleEN: String
        let keywords: [String]

        var displaySubtitle: String { L10n.localized(zh: subtitle, en: subtitleEN) }
    }

    private struct Index: Decodable {
        let version: Int
        let works: [Work]
    }

    let entries: [PanelPluginCatalogEntry]
    let works: [PanelPluginWorkID: Work]

    static func load() throws -> Self {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let url = bundle.url(forResource: "OfficialPlugins", withExtension: "json") else {
            throw PanelPluginFileError.unreadable
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> Self {
        let index = try JSONDecoder().decode(Index.self, from: data)
        let registered = PanelPluginCatalog.builtinEntries()
        let byID = Dictionary(uniqueKeysWithValues: registered.map { ($0.id, $0) })
        guard index.version == 1, index.works.count == registered.count,
              Set(index.works.map(\.id)) == Set(byID.keys) else { throw PanelPluginFileError.invalidMetadata }
        let entries = try index.works.map { work -> PanelPluginCatalogEntry in
            guard let entry = byID[work.id], !work.subtitle.isEmpty, !work.subtitleEN.isEmpty else {
                throw PanelPluginFileError.invalidMetadata
            }
            try entry.manifest.validate(allowReserved: true)
            return entry
        }
        return Self(entries: entries, works: Dictionary(uniqueKeysWithValues: index.works.map { ($0.id, $0) }))
    }
}

enum PanelPluginCatalog {
    /// 随应用分发的示例作品文件。只在打开插件集市时读取，面板展开路径不接触磁盘。
    static func loadSamples() throws -> [PanelPluginManifest] {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let url = bundle.url(forResource: "PluginGallery", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            throw PanelPluginFileError.unreadable
        }
        return try decodeSamples(data)
    }

    static func decodeSamples(_ data: Data) throws -> [PanelPluginManifest] {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !entries.isEmpty else { throw PanelPluginFileError.unreadable }
        let manifests = try entries.map {
            try PanelPluginManifest.decode(JSONSerialization.data(withJSONObject: $0))
        }
        guard Set(manifests.map(\.id)).count == manifests.count,
              !manifests.contains(where: { $0.id.isBuiltin }) else {
            throw PanelPluginFileError.unreadable
        }
        return manifests
    }

    static func builtinEntries() -> [PanelPluginCatalogEntry] {
        PanelPluginKind.allCases.map { PanelPluginCatalogEntry(manifest: .builtin($0), origin: .builtin) }
    }
}

/// 本地导入 / 示例预览的结果。预览阶段不写入任何数据，用户确认后才调用 store。
struct PanelPluginImportPreview: Equatable {
    enum Action: Equatable {
        case install
        case update(existingVersion: String)
        case alreadyInstalled(version: String)
    }

    let manifest: PanelPluginManifest
    let origin: PanelPluginOrigin
    let action: Action
    let original: PanelPluginLibrary
    let sourceName: String?
    /// 更新前已安装的记录，用于展示变化与当前设置。
    let installedBefore: InstalledPanelPlugin?

    /// 更新时新增的能力声明，需要在确认前明确展示。
    var addedCapabilities: [PanelPluginCapability] {
        guard case .update = action, let previous = installedBefore?.manifest else { return [] }
        return manifest.capabilities.filter { !previous.capabilities.contains($0) }
    }

    var removedCapabilities: [PanelPluginCapability] {
        guard case .update = action, let previous = installedBefore?.manifest else { return [] }
        return previous.capabilities.filter { !manifest.capabilities.contains($0) }
    }

    /// 更新时来源发生变化（如用本地导入包更新随应用分发的示例作品）。
    var originChanged: Bool {
        guard case .update = action, let previous = installedBefore else { return false }
        return previous.origin != origin
    }

    func changeSummary() -> [String] {
        guard case .update = action, let previous = installedBefore?.manifest else { return [] }
        var lines: [String] = []
        if let previousOrigin = installedBefore?.origin, previousOrigin != origin {
            lines.append(L10n.localized(zh: "来源：\(previousOrigin.badge) → \(origin.badge)",
                                        en: "source: \(previousOrigin.badge) → \(origin.badge)"))
        }
        if previous.name != manifest.name || previous.nameEN != manifest.nameEN {
            lines.append(L10n.localized(zh: "名称", en: "name"))
        }
        if previous.summary != manifest.summary || previous.summaryEN != manifest.summaryEN {
            lines.append(L10n.localized(zh: "简介", en: "summary"))
        }
        if previous.defaultConfiguration != manifest.defaultConfiguration {
            lines.append(L10n.localized(zh: "默认配置", en: "default configuration"))
        }
        if previous.icon != manifest.icon { lines.append(L10n.localized(zh: "图标", en: "icon")) }
        if previous.category != manifest.category { lines.append(L10n.localized(zh: "分类", en: "category")) }
        if previous.license != manifest.license { lines.append(L10n.localized(zh: "许可", en: "license")) }
        for capability in addedCapabilities {
            lines.append(L10n.localized(zh: "新增能力：" + capability.title,
                                        en: "new capability: " + capability.title))
        }
        for capability in removedCapabilities {
            lines.append(L10n.localized(zh: "移除能力：" + capability.title,
                                        en: "removed capability: " + capability.title))
        }
        return lines
    }
}

enum PanelPluginImport {
    static func resolve(data: Data, origin: PanelPluginOrigin, library: PanelPluginLibrary,
                        sourceName: String? = nil) throws -> PanelPluginImportPreview {
        let manifest = try PanelPluginManifest.decode(data)
        return try resolve(manifest: manifest, origin: origin, library: library, sourceName: sourceName)
    }

    static func resolve(manifest: PanelPluginManifest, origin: PanelPluginOrigin, library: PanelPluginLibrary,
                        sourceName: String? = nil) throws -> PanelPluginImportPreview {
        guard origin != .builtin, !manifest.id.isReserved else { throw PanelPluginFileError.reservedIdentifier }
        try manifest.validate()
        if let existing = library.plugin(manifest.id) {
            if existing.manifest == manifest {
                return PanelPluginImportPreview(
                    manifest: manifest, origin: existing.origin, action: .alreadyInstalled(version: existing.version.description),
                    original: library, sourceName: sourceName, installedBefore: existing)
            }
            guard manifest.kind == existing.kind else { throw PanelPluginFileError.typeMismatch }
            guard manifest.version > existing.version else {
                throw PanelPluginFileError.versionConflict(existing: existing.version.description,
                                                           incoming: manifest.version.description)
            }
            return PanelPluginImportPreview(
                manifest: manifest, origin: origin, action: .update(existingVersion: existing.version.description),
                original: library, sourceName: sourceName, installedBefore: existing)
        }
        guard library.installed.count < PanelPluginLibrary.maximumWorks else {
            throw PanelPluginFileError.limitReached
        }
        return PanelPluginImportPreview(
            manifest: manifest, origin: origin, action: .install,
            original: library, sourceName: sourceName, installedBefore: nil)
    }

    static func change(for preview: PanelPluginImportPreview) -> PanelPluginLibrary.Change? {
        switch preview.action {
        case .install: return .install(preview.manifest, origin: preview.origin)
        case .update: return .update(preview.manifest, origin: preview.origin)
        case .alreadyInstalled: return nil
        }
    }
}
