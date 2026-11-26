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
    let toDetail: Bool
}

struct MediaCardHeroView: View {
    let mediaManager: MediaManager
    let transition: MediaHeroTransition
    /// 英雄层当前所在的内容宽度。源几何记录的是旧宽度坐标；每次渲染都按
    /// 当前宽度换算，而不是等目标测量完成后再改一次几何，否则首帧会先落在终点。
    let panelWidth: CGFloat
    let fill: Color

    @State private var startedAt: Date?
    @State private var progressValue: CGFloat = 0
    private static let ticker = Timer.publish(every: 1.0 / 120.0, on: .main, in: .common).autoconnect()

    /// 缓出曲线。逐帧写进 `progressValue`，不能用 SwiftUI 隐式动画：插入英雄层和
    /// 设 progress 会合并提交，首帧直接落在终点。缓出比弹簧更快到达稳态，但前半程
    /// 走得更均匀，封面从概览矩形滑到详情矩形时不会“先猛冲、后停住”。
    private func progress(at elapsed: TimeInterval) -> CGFloat {
        let t = min(max(elapsed / IslandMotion.mediaHeroDuration, 0), 1)
        let inverse = 1 - t
        return CGFloat(1 - inverse * inverse * inverse)
    }


    /// 目标几何一到就起跳会被面板换宽/详情页首轮布局占住主线程，计时器在 0→0.15s
    /// 之间完全不跑，恢复时 progress 已经接近 1，看起来还是一帧闪现。
    /// 这里先确认主队列能在 1/120s 内回话，再记 `startedAt`，让动画从 0 开始。
    private func armStartWhenMainRunLoopIsFree(attempt: Int = 0) {
        guard startedAt == nil else { return }
        guard attempt < 30 else {
            startedAt = Date().addingTimeInterval(0.02)
            progressValue = 0
            return
        }
        let interval = 1.0 / 120.0
        let scheduled = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [self] in
            guard startedAt == nil else { return }
            let lateness = Date().timeIntervalSince(scheduled) - interval
            if lateness < 0.025 {
                startedAt = Date().addingTimeInterval(0.02)
                progressValue = 0
            } else {
                armStartWhenMainRunLoopIsFree(attempt: attempt + 1)
            }
        }
    }

    var body: some View {
        heroBody(t: progressValue)
        .onReceive(Self.ticker) { date in
            guard transition.targetReady, let startedAt else {
                progressValue = 0
                return
            }
            let elapsed = date.timeIntervalSince(startedAt)
            progressValue = elapsed <= 0 ? 0 : progress(at: elapsed)
        }
        .onAppear {
            if transition.targetReady, startedAt == nil {
                armStartWhenMainRunLoopIsFree()
            }
        }
        .onChange(of: transition.targetReady) { _, ready in
            if ready {
                armStartWhenMainRunLoopIsFree()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func heroBody(t rawT: CGFloat) -> some View {
        let t = min(max(rawT, 0), 1)
        let sourceWidth = transition.sourcePanelWidth ?? panelWidth
        let dx = abs(sourceWidth - panelWidth) > 0.5 ? (panelWidth - sourceWidth) / 2 : 0
        // 目标测量完成前，面板窗口还停在概览高度，根内容会在窗口里垂直居中，
        // 使英雄层整体上移约一个 header 的高度。先用同样量的临时下移抵消；
        // 目标就绪时窗口已经长到详情高度，这段补偿同时撤掉，画面不会上下跳。
        let pendingY: CGFloat = transition.targetReady ? 0 : 47
        let source = transition.source.offsetBy(dx: dx, dy: pendingY)
        let target = transition.targetReady ? transition.target : source
        let card = interpolate(source.card, target.card, t: t) ?? source.card
        let artwork = interpolate(source.part(.artwork), target.part(.artwork), t: t)
        let info = interpolate(source.part(.info), target.part(.info), t: t)
        let controls = interpolate(source.part(.controls), target.part(.controls), t: t)
        let header: CGRect? = {
            guard let rect = source.part(.header) else { return nil }
            guard target.part(.header) == nil else { return nil }
            return rect
        }()
        return ZStack(alignment: .topLeading) {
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
                heroInfo(t: t)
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
