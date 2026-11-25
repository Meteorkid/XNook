import CoreGraphics
import SwiftUI

/// 媒体卡片内部可单独参与转场的元素。
///
/// 这些矩形都由 `MediaWidgetView` 在**未应用外层缩放**的局部坐标系里测量；
/// 面板层再把它们加上卡片矩形的原点，得到内容区坐标。这样英雄转场里的封面、
/// 信息和按钮可以保持真实尺寸移动，而不是被 `scaleEffect` 一起压扁。
enum MediaCardPart: Hashable {
    case header
    case artwork
    case info
    case controls
}

struct MediaCardPartFrameKey: PreferenceKey {
    static var defaultValue: [MediaCardPart: CGRect] = [:]

    static func reduce(value: inout [MediaCardPart: CGRect], nextValue: () -> [MediaCardPart: CGRect]) {
        value.merge(nextValue()) { _, next in next }
    }
}

/// 一页媒体卡片的完整几何：外框 + 内部元素。
/// 所有矩形都位于面板内容区坐标系 `ExpandedPanelView.cardSpace`。
struct MediaCardGeometry: Equatable {
    let card: CGRect
    let parts: [MediaCardPart: CGRect]

    func part(_ part: MediaCardPart) -> CGRect? {
        parts[part]
    }
}
