import CoreGraphics
import Foundation

struct PanelGridGeometry {
    static let spacing: CGFloat = 8
    static let rowHeight: CGFloat = 40
    private static let wideGridWidth: CGFloat = 752

    static func frames(for configuration: PanelLayoutConfiguration, width: CGFloat, isEditing: Bool = false) -> [PanelModuleID: CGRect] {
        guard width.isFinite, width > 0 else { return [:] }
        var visible = configuration.normalized().visibleItems
        if width <= 504 {
            for index in visible.indices { visible[index].columns = 12 }
        } else if width < wideGridWidth {
            // 同排的 8+4 在中等宽度需要一起变成 6+6，否则小卡变宽会把另一张挤到下一行。
            let compactRows = Set(visible.filter { $0.columns == 4 }.map(\.row))
            for index in visible.indices where compactRows.contains(visible[index].row) {
                visible[index].columns = 6
            }
        }
        let cell = max(0, (width - spacing * 11) / 12)
        var needsPacking = width < wideGridWidth
        for index in visible.indices where !isEditing && visible[index].id == .media {
            let cardWidth = CGFloat(visible[index].columns) * cell + CGFloat(visible[index].columns - 1) * spacing
            let contentWidth = cardWidth - ExpandedPanelLayout.cardPadding * 2
            let minimumRows = contentWidth < 111 ? 8 : (contentWidth < 223 ? 6 : 4)
            if visible[index].rows < minimumRows {
                visible[index].rows = minimumRows
                needsPacking = true
            }
        }
        // 列宽和封面高度都确定后只排一次，跨越断点也不能把下一排的同伴拆开。
        if needsPacking {
            let rowStarts = Dictionary(grouping: visible, by: \.row).values.compactMap { row -> PanelModuleID? in
                guard row.count == 2, row[0].columns + row[1].columns == PanelLayoutConfiguration.columnCount else { return nil }
                return row[0].id
            }
            visible = PanelLayoutConfiguration.packed(visible, startingNewRowsWith: Set(rowStarts))
        }
        return Dictionary(uniqueKeysWithValues: visible.map { item in
            let x = CGFloat(item.column) * (cell + spacing)
            let y = CGFloat(item.row) * (rowHeight + spacing)
            let frameWidth = CGFloat(item.columns) * cell + CGFloat(item.columns - 1) * spacing
            let frameHeight = CGFloat(item.rows) * rowHeight + CGFloat(item.rows - 1) * spacing
            let frame = CGRect(x: x, y: y, width: min(width, frameWidth), height: frameHeight)
            return (item.id, frame)
        })
    }

    /// 自动展示高度不属于用户保存的网格；模式切换后不再接受另一模式的旧测量。
    static func measurementSignature(for configuration: PanelLayoutConfiguration, fitsContent: Bool) -> String {
        configuration.signature + (fitsContent ? "|contentFit=1" : "")
    }

    /// 单列一定不会错行。预览和方案库同时检查原始网格与双列重排后的网格。
    static func mayRequireFixedHeight(_ layout: PanelLayoutConfiguration) -> Bool {
        [wideGridWidth, wideGridWidth - 1].contains { width in
            hasStaggeredRows(frames(for: layout, width: width, isEditing: true))
        }
    }

    private static func hasStaggeredRows(_ frames: [PanelModuleID: CGRect]) -> Bool {
        frames.values.contains { frame in
            frames.values.contains { $0.minY > frame.minY && $0.minY < frame.maxY }
        }
    }

    /// 默认网格按原行带收拢；只投影 CGRect，不改变任何保存的列、行或组件顺序。
    static func contentFittedFrames(
        for configuration: PanelLayoutConfiguration,
        width: CGFloat,
        measuredHeights: [PanelModuleID: CGFloat]
    ) -> [PanelModuleID: CGRect] {
        let fallback = frames(for: configuration, width: width)
        let base = frames(for: configuration, width: width, isEditing: true)
        guard !hasStaggeredRows(base) else { return fallback }
        let bands = Dictionary(grouping: base, by: { $0.value.minY }).sorted { $0.key < $1.key }

        var result: [PanelModuleID: CGRect] = [:]
        var y: CGFloat = 0
        for band in bands {
            let height = band.value.map { id, frame -> CGFloat in
                guard let measured = measuredHeights[id], measured.isFinite, measured > 0 else {
                    return fallback[id]?.height ?? frame.height
                }
                return max(44, ceil(measured))
            }.max() ?? 44
            guard height.isFinite, (y + height + spacing).isFinite else { return fallback }
            for (id, frame) in band.value {
                result[id] = CGRect(x: frame.minX, y: y, width: frame.width, height: height)
            }
            y += height + spacing
        }
        return result
    }

    static func height(for configuration: PanelLayoutConfiguration, width: CGFloat, isEditing: Bool = false) -> CGFloat {
        frames(for: configuration, width: width, isEditing: isEditing).values.map(\.maxY).max() ?? 0
    }
}
