import Foundation
import Observation

@Observable @MainActor
final class PanelLayoutStore {
    static let storageKey = "panelLayout.v1"
    static let recoveryBackupKey = "panelLayout.v1.recoveryBackup"
    static let undoKey = "panelLayout.v1.undo"

    struct Undo: Codable, Equatable {
        let previous: PanelLayoutConfiguration
        let wasSaved: Bool
        let appliedSignature: String
    }

    let defaults: UserDefaults
    private(set) var configuration: PanelLayoutConfiguration
    private(set) var loadError: String?
    private(set) var hasSavedConfiguration = false
    private var savedLayoutFitsContent = false

    var canEdit: Bool { loadError == nil }

    var availableUndo: Undo? {
        guard canEdit, hasSavedConfiguration, let data = defaults.data(forKey: Self.undoKey),
              let undo = try? JSONDecoder().decode(Undo.self, from: data),
              undo.appliedSignature == configuration.signature,
              (try? undo.previous.validate()) != nil else { return nil }
        return undo
    }

    func shouldFitDefaultContent(
        automaticallyFit: Bool, isEditing: Bool = false, isOverview: Bool = true
    ) -> Bool {
        automaticallyFit && (!hasSavedConfiguration || savedLayoutFitsContent)
            && loadError == nil && !isEditing && isOverview
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        configuration = .factoryDefault
        reload()
    }

    func reload() {
        let stored = defaults.object(forKey: Self.storageKey)
        hasSavedConfiguration = stored != nil
        guard let stored else {
            configuration = legacyLayout()
            loadError = nil
            return
        }
        do {
            guard let data = stored as? Data else { throw PanelLayoutError.unreadableStorage }
            let header = try JSONDecoder().decode(VersionHeader.self, from: data)
            guard header.version == PanelLayoutConfiguration.currentVersion else {
                throw PanelLayoutError.unsupportedVersion(header.version)
            }
            let decoded = try JSONDecoder().decode(PanelLayoutConfiguration.self, from: data)
            try decoded.validate()
            useSavedLayout(decoded)
            loadError = nil
        } catch {
            loadError = (error as? PanelLayoutError ?? .unreadableStorage).localizedDescription
        }
    }

    func save(_ configuration: PanelLayoutConfiguration) throws {
        guard canEdit else { throw PanelLayoutError.recoveryRequired }
        try persist(configuration)
    }

    func apply(_ configuration: PanelLayoutConfiguration, replacingSignature expectedSignature: String) throws {
        reload()
        guard canEdit else { throw PanelLayoutError.recoveryRequired }
        try configuration.validate()
        guard self.configuration.signature == expectedSignature else { throw PanelLayoutError.changedSincePreview }
        guard self.configuration.signature != configuration.signature else { return }
        let undo = Undo(previous: self.configuration, wasSaved: hasSavedConfiguration,
                        appliedSignature: configuration.signature)
        try persist(configuration, undo: undo)
    }

    func restore(_ undo: Undo) throws {
        reload()
        guard canEdit else { throw PanelLayoutError.recoveryRequired }
        guard availableUndo == undo else { throw PanelLayoutError.changedSincePreview }
        if !undo.wasSaved && legacyLayout() == undo.previous {
            // 未曾手动保存的布局仍由旧版组件开关驱动，撤销不能把它固化成自定义网格。
            defaults.removeObject(forKey: Self.storageKey)
            defaults.removeObject(forKey: Self.undoKey)
            reload()
        } else {
            try persist(undo.previous)
        }
    }

    private func legacyLayout() -> PanelLayoutConfiguration {
        let enabled = defaults.data(forKey: "enabledWidgets")
            .flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) }
            ?? PanelLayoutConfiguration.defaultWidgetIDs
        let history = defaults.object(forKey: "showNookFlowHistory") == nil
            ? SettingsDefaults.bool(for: "showNookFlowHistory", fallback: true)
            : defaults.bool(forKey: "showNookFlowHistory")
        return .legacy(enabledWidgetIDs: enabled, showHistory: history)
    }

    /// 仅由用户明确选择恢复默认布局触发，允许替换损坏或未来版本的数据。
    func reset() throws {
        if loadError != nil, defaults.object(forKey: Self.recoveryBackupKey) == nil,
           let original = defaults.object(forKey: Self.storageKey) {
            defaults.set(original, forKey: Self.recoveryBackupKey)
        }
        try persist(.factoryDefault)
    }

    private func persist(_ configuration: PanelLayoutConfiguration, undo: Undo? = nil) throws {
        try configuration.validate()
        let data = try JSONEncoder().encode(configuration)
        if let undo {
            defaults.set(try JSONEncoder().encode(undo), forKey: Self.undoKey)
        } else {
            defaults.removeObject(forKey: Self.undoKey)
        }
        defaults.set(data, forKey: Self.storageKey)
        useSavedLayout(configuration)
        loadError = nil
    }

    private func useSavedLayout(_ layout: PanelLayoutConfiguration) {
        // 仅在读入或保存时识别旧布局，动画每帧只读结果。
        savedLayoutFitsContent = layout.fitsContent ?? layout.hasStandardPlacement
        configuration = layout
        hasSavedConfiguration = true
    }

    private struct VersionHeader: Decodable {
        let version: Int
    }
}
