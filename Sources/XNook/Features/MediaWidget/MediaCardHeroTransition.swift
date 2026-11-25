import SwiftUI

/// 换页用的共享几何英雄层。
///
/// `CardMorphIn` 只做卡片外框的缩放；它会把详情页内部所有元素一起压扁，导致
/// 封面、标题和播放按钮在概览尺寸里先变成一版“迷你详情”，再突然长回正常大小。
/// 这个英雄层把卡片、封面、信息和按钮分别按各自两端矩形插值，元素保持真实尺寸移动，
/// 到终点后再淡入真实详情页（进度条、歌词等附加信息在最后一小段出现）。
struct MediaHeroTransition: Equatable {
    let source: MediaCardGeometry
    var target: MediaCardGeometry
    let toDetail: Bool
}

struct MediaCardHeroView: View, Animatable {
    let mediaManager: MediaManager
    let transition: MediaHeroTransition
    var progress: CGFloat
    let fill: Color

    /// 自定义视图不会自动插值 `progress`；显式暴露给 SwiftUI 的动画系统，
    /// 否则 `withAnimation` 只会把状态直接改成 1，英雄层一帧到位。
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var t: CGFloat { min(max(progress, 0), 1) }

    private var card: CGRect {
        interpolate(transition.source.card, transition.target.card) ?? transition.source.card
    }

    private var artwork: CGRect? {
        interpolate(transition.source.part(.artwork), transition.target.part(.artwork))
    }

    private var info: CGRect? {
        interpolate(transition.source.part(.info), transition.target.part(.info))
    }

    private var controls: CGRect? {
        interpolate(transition.source.part(.controls), transition.target.part(.controls))
    }

    private var header: CGRect? {
        // 概览有“媒体”标题，详情没有；只保留源端的标题并在前半段淡出。
        guard let rect = transition.source.part(.header) else { return nil }
        guard transition.target.part(.header) == nil else { return nil }
        return rect
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet)
                .fill(fill)
                .frame(width: max(0, card.width), height: max(0, card.height))
                .position(x: card.midX, y: card.midY)

            if let header {
                heroHeader
                    .frame(width: header.width, height: header.height, alignment: .leading)
                    .position(x: header.midX, y: header.midY)
                    .opacity(max(0, 1 - t * 4))
            }

            if let artwork {
                MediaArtworkThumbnail(
                    artwork: mediaManager.currentArtwork,
                    sourceIcon: mediaManager.sourceIcon,
                    artworkVersion: mediaManager.artworkVersion
                )
                .frame(width: artwork.width, height: artwork.height)
                .position(x: artwork.midX, y: artwork.midY)
            }

            if let info {
                heroInfo
                    .frame(width: info.width, height: info.height, alignment: .topLeading)
                    .position(x: info.midX, y: info.midY)
            }

            if let controls {
                heroControls
                    .frame(width: controls.width, height: controls.height)
                    .position(x: controls.midX, y: controls.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var heroHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "music.note")
                .foregroundStyle(.secondary)
            Text(L10n.widgetMedia)
                .fontWeight(.semibold)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 24)
        }
        .font(.system(size: 13))
    }

    private var heroInfo: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(mediaManager.isWaitingForPreferredSource
                 ? L10n.waitingForSource(mediaManager.currentSource?.displayName ?? "")
                 : (mediaManager.currentTitle.isEmpty ? L10n.noTrack : mediaManager.currentTitle))
                .font(.system(size: 13 + 2 * t, weight: .semibold))
                .lineLimit(2)
                .truncationMode(.tail)

            if !mediaManager.currentAlbum.isEmpty {
                Text(mediaManager.currentAlbum)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .lineLimit(1)
            }

            Text(mediaManager.currentArtist.isEmpty ? L10n.unknownArtist : mediaManager.currentArtist)
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(0.65))
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
    }

    private var heroControls: some View {
        HStack(spacing: 0) {
            heroControlButton(icon: "backward.fill", size: 16)
            heroControlButton(icon: mediaManager.isPlaying ? "pause.fill" : "play.fill", size: 20)
            heroControlButton(icon: "forward.fill", size: 16)
        }
        .foregroundStyle(.primary)
    }

    private func heroControlButton(icon: String, size: CGFloat) -> some View {
        Image(systemName: icon)
            .font(.system(size: size, weight: .semibold))
            .frame(width: 37, height: 37)
    }

    private func interpolate(_ start: CGRect?, _ end: CGRect?) -> CGRect? {
        switch (start, end) {
        case let (start?, end?):
            return CGRect(
                x: start.minX + (end.minX - start.minX) * t,
                y: start.minY + (end.minY - start.minY) * t,
                width: start.width + (end.width - start.width) * t,
                height: start.height + (end.height - start.height) * t
            )
        case let (start?, nil):
            return start
        case let (nil, end?):
            return end
        case (nil, nil):
            return nil
        }
    }
}
