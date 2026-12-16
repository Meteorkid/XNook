import Foundation

/// 独立的分享格式。只允许版式、作者主动填写的文字和版本，不接收布局库或偏好的整份备份。
struct PanelLayoutPackage: Codable, Equatable {
    static let maximumBytes = 32 * 1024
    private(set) var format = "xnook.layout"
    private(set) var version = 1
    var name: String
    var author = ""
    var summary = ""
    var revision = 1
    var nameEN: String?
    var summaryEN: String?
    let configuration: PanelLayoutConfiguration

    var displayName: String { L10n.localized(zh: name, en: nameEN ?? name) }
    var displaySummary: String { L10n.localized(zh: summary, en: summaryEN ?? summary) }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        // 将来内部布局增加字段时，不能静默把它们带进分享文件。
        try Self.checkFields(in: data)
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        try checkFields(in: data)
        guard let package = try? JSONDecoder().decode(Self.self, from: data) else {
            throw LayoutPackageError.invalidFile
        }
        try package.validate()
        return package
    }

    static func read(from url: URL) throws -> Self {
        guard url.isFileURL else { throw LayoutPackageError.invalidFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw LayoutPackageError.invalidFile }
        guard (info.fileSize ?? 0) <= maximumBytes else { throw LayoutPackageError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maximumBytes,
              let chunk = try handle.read(upToCount: maximumBytes + 1 - data.count), !chunk.isEmpty {
            data.append(chunk)
        }
        return try decode(data)
    }

    private static func checkFields(in data: Data) throws {
        guard data.count <= maximumBytes else { throw LayoutPackageError.tooLarge }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["format"] as? String == "xnook.layout" else { throw LayoutPackageError.invalidFile }
        guard object["version"] as? Int == 1 else { throw LayoutPackageError.unsupported }
        guard Set(object.keys).isSubset(of: ["format", "version", "name", "author", "summary",
                                             "revision", "nameEN", "summaryEN", "configuration"]),
              let layout = object["configuration"] as? [String: Any],
              Set(layout.keys).isSubset(of: ["version", "fitsContent", "items"]),
              let items = layout["items"] as? [[String: Any]],
              items.allSatisfy({ Set($0.keys).isSubset(of: ["id", "column", "row", "columns", "rows", "isVisible"]) })
        else { throw LayoutPackageError.invalidFile }
    }

    private func validate() throws {
        func valid(_ text: String, limit: Int, required: Bool = false) -> Bool {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (!required || !trimmed.isEmpty) && text == trimmed && text.count <= limit
                && text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        }
        guard valid(name, limit: 40, required: true), valid(nameEN ?? name, limit: 40, required: true),
              valid(author, limit: 40), valid(summary, limit: 140), valid(summaryEN ?? "", limit: 140),
              (1...9999).contains(revision) else { throw LayoutPackageError.metadata }
        do { try configuration.validate() }
        catch { throw LayoutPackageError.invalidFile }
    }
}

enum LayoutPackageError: LocalizedError, Equatable {
    case invalidFile, unsupported, tooLarge, metadata, galleryUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidFile:
            return L10n.localized(zh: "布局文件无效，请选择由 X Nook 导出的 JSON 文件。",
                                  en: "Invalid layout. Choose a JSON file exported by X Nook.")
        case .unsupported:
            return L10n.localized(zh: "此布局文件需要更新版本的 X Nook。", en: "This layout requires a newer X Nook.")
        case .tooLarge:
            return L10n.localized(zh: "布局文件不能超过 32 KB。", en: "Layout files must be 32 KB or smaller.")
        case .metadata:
            return L10n.localized(zh: "请填写名称。名称和作者各限 40 字，简介限 140 字，不能换行。版本号为 1–9999。",
                                  en: "A name is required. Use up to 40 characters for name and author, 140 for the description, no line breaks, and a revision from 1 to 9999.")
        case .galleryUnavailable:
            return L10n.localized(zh: "无法读取内置集市，仍可导入本地文件。", en: "The gallery is unavailable. You can still import a file.")
        }
    }
}

enum PanelLayoutGallery {
    /// 只在进入集市时读取随应用分发的离线目录，展开小岛不接触磁盘。
    static func load() throws -> [PanelLayoutPackage] {
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let url = bundle.url(forResource: "LayoutGallery", withExtension: "json") else {
            throw LayoutPackageError.galleryUnavailable
        }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> [PanelLayoutPackage] {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !entries.isEmpty else { throw LayoutPackageError.galleryUnavailable }
        let packages = try entries.map { try PanelLayoutPackage.decode(JSONSerialization.data(withJSONObject: $0)) }
        guard Set(packages.map(\.configuration.signature)).count == packages.count else {
            throw LayoutPackageError.galleryUnavailable
        }
        return packages
    }
}
