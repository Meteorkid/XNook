import SwiftUI

/// 换页用的共享几何英雄层。
///
/// `CardMorphIn` 只做卡片外框的缩放；它会把详情页内部所有元素一起压扁，导致
/// 封面、标题和播放按钮在概览尺寸里先变成一版“迷你详情”，再突然长回正常大小。
/// 这个英雄层把卡片、封面、信息和按钮分别按各自两端矩形插值，元素保持真实尺寸移动，
/// 到终点后再淡入真实详情页（进度条、歌词等附加信息在最后一小段出现）。
struct MediaHeroTransition: Equatable {
    var source: MediaCardGeometry
    /// 源几何测量时所在的内容宽度，用于校正换页后的内容原点。
    var sourcePanelWidth: CGFloat?
    var target: MediaCardGeometry
    /// 目标端测量到齐后才开始计时，避免英雄层先按源几何启动、目标迟到造成二次跳变。
    var targetReady: Bool
    /// 目标几何测量时所在的内容宽度。换页动画中面板宽度在变，
    /// 用它把目标矩形固定到屏幕上的终点位置。
    var targetPanelWidth: CGFloat? = nil
    let toDetail: Bool
}

struct MediaCardHeroView: View, Animatable {
    let mediaManager: MediaManager
    let transition: MediaHeroTransition
    /// 英雄层当前所在的内容宽度。源几何记录的是旧宽度坐标；每次渲染都按
    /// 当前宽度换算，而不是等目标测量完成后再改一次几何，否则首帧会先落在终点。
    let panelWidth: CGFloat
    /// 当前实际显示的面板宽度（会随转场从 816 收到 460）。
    let displayedPanelWidth: CGFloat
    let fill: Color
    /// 进度由面板外壳统一驱动。英雄层不再自己计时：顶部、背景、卡片必须读同一个
    /// 数字，否则某一边晚一帧就会重新出现“上面先收完、下面还在飞”。
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    /// 终场落位进度：反向换页时卡片已经在正中缩到网格大小，最后 0.16s 内
    /// 和概览页交叉淡入一起滑到左侧槽位，避免提前贴左或压住日历。

    var body: some View {
        heroBody(t: progress)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func heroBody(t rawT: CGFloat) -> some View {
        let t = min(max(rawT, 0), 1)
        let sourceWidth = transition.sourcePanelWidth ?? panelWidth
        let sourceDx = abs(displayedPanelWidth - sourceWidth) > 0.5
            ? (displayedPanelWidth - sourceWidth) / 2 : 0
        // 目标页是在当前显示宽度下量出来的矩形，也必须按同一宽度差补回，
        // 否则它会被当成“已经收窄的位置”，到终点比真实页面偏右半个差值。
        let targetWidth = transition.targetPanelWidth ?? panelWidth
        let targetDx = abs(displayedPanelWidth - targetWidth) > 0.5
            ? (displayedPanelWidth - targetWidth) / 2 : 0
        // 目标测量完成前，面板窗口还停在概览高度，根内容会在窗口里垂直居中，
        // 使英雄层整体上移约一个 header 的高度。先用同样量的临时下移抵消；
        // 目标就绪时窗口已经长到详情高度，这段补偿同时撤掉，画面不会上下跳。
        let pendingY: CGFloat = transition.targetReady ? 0 : 47
        let source = transition.source.offsetBy(dx: sourceDx, dy: pendingY)
        let target = transition.targetReady
            ? transition.target.offsetBy(dx: targetDx)
            : source
        let landT: CGFloat = transition.toDetail ? t : 0
        let card: CGRect
        let artwork: CGRect?
        let info: CGRect?
        let controls: CGRect?
        let adjustedTargetParts: [MediaCardPart: CGRect]
        if transition.toDetail {
            card = interpolate(source.card, target.card, t: t) ?? source.card
            artwork = interpolate(source.part(.artwork), target.part(.artwork), t: t)
            info = interpolate(source.part(.info), target.part(.info), t: t)
            controls = interpolate(source.part(.controls), target.part(.controls), t: t)
            adjustedTargetParts = target.parts
        } else {
            // 面板放大过程中卡片始终居中，只把宽高按同一进度缩到网格卡尺寸；
            // 真正落到左槽留到终场交叉淡入，避免宽画布里出现“左侧一张卡、右边全黑”。
            let sizeT = t
            let width = source.card.width + (target.card.width - source.card.width) * sizeT
            let height = source.card.height + (target.card.height - source.card.height) * sizeT
            let centeredX = displayedPanelWidth / 2 - width / 2
            let x = centeredX + (target.card.minX - centeredX) * landT
            let y = source.card.minY + (target.card.minY - source.card.minY) * sizeT
            card = CGRect(x: x, y: y, width: width, height: height)
            adjustedTargetParts = target.parts.mapValues {
                Self.fit($0, from: target.card, into: card)
            }
            artwork = interpolate(source.part(.artwork), adjustedTargetParts[.artwork], t: max(sizeT, landT))
            info = interpolate(source.part(.info), adjustedTargetParts[.info], t: max(sizeT, landT))
            controls = interpolate(source.part(.controls), adjustedTargetParts[.controls], t: max(sizeT, landT))
        }
        // 反向终态的矩形由概览页在另一套内容坐标里量出，和英雄层卡片原点差
        // 约(12.5, -6)pt；按进度补回去，落点和真实模块重合，交接不会横向跳一下。
        let reverseFix = transition.toDetail ? CGPoint.zero : CGPoint(x: -12.5 * t, y: 6 * t)
        let fixedArtwork = artwork?.offsetBy(dx: reverseFix.x, dy: reverseFix.y)
        let fixedInfo = info?.offsetBy(dx: reverseFix.x, dy: reverseFix.y)
        let fixedControls = controls?.offsetBy(dx: reverseFix.x, dy: reverseFix.y)
        let header: CGRect? = {
            guard let rect = source.part(.header) else { return nil }
            guard target.part(.header) == nil else { return nil }
            return rect
        }()
        let base = ZStack(alignment: .topLeading) {
            if !transition.toDetail {
                // 概览媒体模块的底板比内容矩形四周各大 16pt（MediaAmbientBackground 的
                // cardPadding）。反向落位时英雄层必须把这块底板也画出来，否则交接那一拍
                // 卡片会从 232 宽突然长到 264 宽，看起来就是“媒体卡跳了一下”。
                RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet)
                    .fill(fill)
                    .frame(width: max(0, card.width + ExpandedPanelLayout.cardPadding * 2),
                           height: max(0, card.height + ExpandedPanelLayout.cardPadding * 2))
                    .position(x: card.midX, y: card.midY)

            }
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

            if let artwork = fixedArtwork {
                MediaArtworkThumbnail(
                    artwork: mediaManager.currentArtwork,
                    sourceIcon: mediaManager.sourceIcon,
                    artworkVersion: mediaManager.artworkVersion
                )
                .frame(width: artwork.width, height: artwork.height)
                .position(x: artwork.midX, y: artwork.midY)
            }

            if let info = fixedInfo {
                heroInfo(t: t)
                    .frame(width: info.width, height: info.height, alignment: .topLeading)
                    .position(x: info.midX, y: info.midY)
            }

            if let controls = fixedControls {
                heroControls
                    .frame(width: controls.width, height: controls.height)
                    .position(x: controls.midX, y: controls.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        return ZStack(alignment: .topLeading) {
            base
            if !transition.toDetail {
                // 概览模块的表头贴在卡片内容左上角，位置和 `target.parts[.header]`
                // 量到的坐标系差约 10pt；这里直接按卡片几何画，落点和真实模块一致。
                let rect = CGRect(x: card.minX + 2, y: card.minY + 7,
                                  width: max(0, card.width - 4), height: 24)
                heroHeader
                    .frame(width: max(0, rect.width), height: rect.height, alignment: .leading)
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(min(max(t / 0.5, 0), 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    private func heroInfo(t: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(mediaManager.isWaitingForPreferredSource
                 ? L10n.waitingForSource(mediaManager.currentSource?.displayName ?? "")
                 : (mediaManager.currentTitle.isEmpty ? L10n.noTrack : mediaManager.currentTitle))
                .font(.system(size: 13 + 2 * (transition.toDetail ? t : 1 - t), weight: .semibold))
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

    /// 把目标端内部元素从目标卡片坐标系等比映射到当前（可能还在居中/变大的）卡片框里。
    private static func fit(_ rect: CGRect, from card: CGRect, into target: CGRect) -> CGRect {
        guard card.width > 0, card.height > 0 else { return rect }
        let sx = target.width / card.width
        let sy = target.height / card.height
        return CGRect(x: target.minX + (rect.minX - card.minX) * sx,
                      y: target.minY + (rect.minY - card.minY) * sy,
                      width: rect.width * sx,
                      height: rect.height * sy)
    }

    private func interpolate(_ start: CGRect?, _ end: CGRect?, t: CGFloat) -> CGRect? {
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
