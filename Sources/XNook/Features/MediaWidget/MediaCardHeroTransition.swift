import SwiftUI

struct MediaPageTransition: Equatable {
    let id = UUID()
    let toDetail: Bool
    let sourceSize: CGSize
    let targetWidth: CGFloat
    var targetHeight: CGFloat? = nil
    var progress: CGFloat = 0
    var artwork: MediaArtworkTransition? = nil

    var displayedSize: CGSize {
        guard let targetHeight else { return sourceSize }
        return CGSize(
            width: sourceSize.width + (targetWidth - sourceSize.width) * progress,
            height: sourceSize.height + (targetHeight - sourceSize.height) * progress
        )
    }

    /// 窗口先容纳两个页面中的较大尺寸，让外壳变形时不会裁掉旧页面或新页面。
    var windowSize: CGSize {
        guard let targetHeight else { return sourceSize }
        return CGSize(width: max(sourceSize.width, targetWidth), height: max(sourceSize.height, targetHeight))
    }

    func opacity(isSource: Bool) -> Double {
        guard artwork != nil else { return Double(isSource ? 1 - progress : progress) }
        // 单张封面保持可见，标题和控件错开淡变，免得两套文字在中间叠读。
        let t = Double(progress)
        return isSource ? max(0, 1 - t / 0.66) : max(0, (t - 0.34) / 0.66)
    }

    static func easedProgress(elapsed: TimeInterval) -> CGFloat {
        let t = CGFloat(min(max(elapsed / IslandMotion.mediaHeroDuration, 0), 1))
        return t * t * (3 - 2 * t)
    }
}

struct MediaArtworkTransition: Equatable {
    /// 两端的 x 相对各自面板中心，y 相对共同的内容区顶边。
    let source: CGRect
    let destination: CGRect

    func frame(progress: CGFloat, panelWidth: CGFloat) -> CGRect {
        CGRect(
            x: panelWidth / 2 + source.minX + (destination.minX - source.minX) * progress,
            y: source.minY + (destination.minY - source.minY) * progress,
            width: source.width + (destination.width - source.width) * progress,
            height: source.height + (destination.height - source.height) * progress
        )
    }
}

struct MediaArtworkHeroView: View {
    let mediaManager: MediaManager
    let frame: CGRect

    var body: some View {
        MediaArtworkThumbnail(
            artwork: mediaManager.currentArtwork,
            sourceIcon: mediaManager.sourceIcon,
            artworkVersion: mediaManager.artworkVersion
        )
        .frame(width: frame.width, height: frame.height)
        .expandedPanelDebugFrame(id: "mediaTransitionArtwork")
        .offset(x: frame.minX, y: frame.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
