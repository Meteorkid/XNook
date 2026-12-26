import SwiftUI

/// 首屏只显示目录信息，点进详情或将卡片放到面板后才订阅实时读数。
struct OfficialPluginShelf: View {
    let entries: [PanelPluginCatalogEntry]
    let catalog: OfficialPluginCatalog?
    let library: PanelPluginLibrary
    let open: (PanelPluginCatalogEntry) -> Void
    let add: (PanelPluginCatalogEntry) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.accentColor)
                Text(L10n.localized(zh: "官方插件", en: "Official Plug-ins")).font(.headline)
                Spacer()
                Text(L10n.localized(zh: "点名称预览 · 添加后显示在概览", en: "Select a name to preview · Add to Overview"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: entries.count, by: 2)), id: \.self) { start in
                    GridRow {
                        if start + 1 < entries.count {
                            tile(entries[start])
                            tile(entries[start + 1])
                        } else {
                            tile(entries[start]).gridCellColumns(2)
                        }
                    }
                }
            }
        }
        .expandedPanelDebugFrame(id: "officialShelf")
    }

    private func tile(_ entry: PanelPluginCatalogEntry) -> some View {
        let manifest = entry.manifest
        let installed = library.plugin(entry.id)
        let subtitle = catalog?.works[entry.id]?.displaySubtitle ?? manifest.displaySummary
        return HStack(spacing: 6) {
            Button { open(entry) } label: {
                HStack(spacing: 8) {
                    Image(systemName: manifest.icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(manifest.kind.tint)
                        .frame(width: 32, height: 32)
                        .background(manifest.kind.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(manifest.displayName).font(.system(size: 13, weight: .semibold))
                            .minimumScaleFactor(0.85)
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.85)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.localized(zh: "预览\(manifest.displayName)", en: "Preview \(manifest.displayName)"))
            .accessibilityIdentifier("pluginDetail-" + entry.id.rawValue)
            .help(manifest.displaySummary)
            if let installed {
                Button(installed.enabled ? L10n.localized(zh: "管理", en: "Manage")
                                         : L10n.localized(zh: "已停用", en: "Disabled")) {
                    open(entry)
                }
                .accessibilityIdentifier("pluginManage-" + entry.id.rawValue)
                .fixedSize()
            } else {
                Button(L10n.localized(zh: "添加", en: "Add")) { add(entry) }
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                    .help(L10n.localized(zh: "添加到概览", en: "Add to Overview"))
                    .accessibilityLabel(L10n.localized(zh: "添加\(manifest.displayName)到概览", en: "Add \(manifest.displayName) to Overview"))
                    .accessibilityIdentifier("pluginAdd-" + entry.id.rawValue)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(IslandStyle.cardRest(for: scheme), in: RoundedRectangle(cornerRadius: 12))
        .expandedPanelDebugFrame(id: "pluginRow-" + entry.id.rawValue)
    }
}
