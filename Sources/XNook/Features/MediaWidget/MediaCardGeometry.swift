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
    static var defaultValue: [Bool: [MediaCardPart: CGRect]] = [:]

    static func reduce(value: inout [Bool: [MediaCardPart: CGRect]], nextValue: () -> [Bool: [MediaCardPart: CGRect]]) {
        // 同一页里每个元素各自上报一次；顶层 key 都是 isDetail，必须把内层字典合并，
        // 不能直接 merge 替换，否则只会留下最后一个元素（实测只剩 controls）。
        for (isDetail, parts) in nextValue() {
            value[isDetail, default: [:]].merge(parts) { _, next in next }
        }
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

    /// 把整组几何水平平移。面板换页时内容宽度会瞬间切到新值并居中，
    /// 源端矩形必须反向补上这段位移，才能让封面继续停在屏幕上的旧位置。
    func offsetBy(dx: CGFloat, dy: CGFloat = 0) -> MediaCardGeometry {
        MediaCardGeometry(
            card: card.offsetBy(dx: dx, dy: dy),
            parts: parts.mapValues { $0.offsetBy(dx: dx, dy: dy) }
        )
    }
}
