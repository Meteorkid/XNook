import SwiftUI

/// 每个滚动页单独报告封面矩形，坐标原点在该页的可见正文左上角。
struct MediaArtworkFrameKey: PreferenceKey {
    static var defaultValue: CGRect? { nil }

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}
