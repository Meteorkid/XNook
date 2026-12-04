import AppKit
import OSLog
import QuartzCore

/// 只在用户开启诊断的会话中创建。各阶段统一使用首个有效输入的单调时钟。
@MainActor
final class PanelExpansionTiming: NSObject {
    enum Source: String {
        case scroll
        case pointer
    }

    enum Stage: String {
        case firstDown
        case pointerAction
        case recognized
        case animationStart
        case reducedMotionStart
        case firstFrame
        case firstFrameUnavailable
        case contentReady
        case contentUnavailable
        case cancelled
    }

    struct Sample: Equatable {
        let expansion: UInt64
        let source: Source
        let stage: Stage
        let milliseconds: Double
    }

    private struct Trace {
        let id: UInt64
        let source: Source
        let start: TimeInterval
        var recognized = false
        var animationStarted = false
        var frameResolved = false
        var contentResolved = false
    }

    @MainActor
    private final class DisplayTarget: NSObject {
        weak var timing: PanelExpansionTiming?

        @objc func sample(_ link: CADisplayLink) {
            guard let timing else {
                link.invalidate()
                return
            }
            timing.sampleFrame(on: link)
        }
    }

    private static let logger = Logger(subsystem: "com.meteorkid.xnook", category: "panel-expansion")
    private let uptime: () -> TimeInterval
    private let sink: (Sample) -> Void
    private var sequence: UInt64 = 0
    private var trace: Trace?
    private var displayLink: CADisplayLink?
    private weak var shell: NSView?
    private var collapsedSize: CGSize = .zero
    private var timeout: Task<Void, Never>?

    init(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         sink: ((Sample) -> Void)? = nil) {
        self.uptime = uptime
        self.sink = sink ?? { sample in
            Self.logger.notice("expansion=\(sample.expansion, privacy: .public) source=\(sample.source.rawValue, privacy: .public) stage=\(sample.stage.rawValue, privacy: .public) elapsedMS=\(sample.milliseconds, privacy: .public)")
        }
    }

    deinit {
        displayLink?.invalidate()
        timeout?.cancel()
    }

    func receiveScroll(_ event: NSEvent, at time: TimeInterval) {
        guard time.isFinite else { return }
        let phase = event.phase
        if !event.hasPreciseScrollingDeltas || !event.momentumPhase.isEmpty
            || !phase.intersection([.ended, .cancelled, .mayBegin]).isEmpty {
            discardPendingSwipe()
            return
        }
        // 无阶段事件只能单帧触发。独立事件不能沿用之前的手势起点。
        if phase.isEmpty || phase.contains(.began) { cancel() }
        guard trace == nil else { return }
        let down = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        guard down.isFinite, down > 0,
              phase.isEmpty || phase.contains(.began) || phase.contains(.changed) else { return }
        sequence &+= 1
        trace = Trace(id: sequence, source: .scroll, start: time)
    }

    func discardPendingSwipe() {
        if trace?.recognized == false { stop() }
    }

    func recognizeSwipe() {
        guard var trace, !trace.recognized else { return }
        trace.recognized = true
        self.trace = trace
        // 只输出真正触发展开的手势，经过小岛的横滑和滚轮不留下记录。
        emit(.firstDown, for: trace, at: trace.start)
        emit(.recognized, for: trace)
    }

    func beginPointerExpansion() {
        let time = uptime()
        cancel()
        sequence &+= 1
        let trace = Trace(id: sequence, source: .pointer, start: time, recognized: true)
        self.trace = trace
        emit(.pointerAction, for: trace, at: time)
    }

    func animationStarting(in contentView: NSView?, reduceMotion: Bool) {
        guard var trace, trace.recognized, !trace.animationStarted else { return }
        let collapsed = IslandSlideAnimator.background(in: contentView)
        let baseline = collapsed?.layer?.bounds.size
        trace.animationStarted = true
        self.trace = trace
        emit(reduceMotion ? .reducedMotionStart : .animationStart, for: trace)
        let id = trace.id
        // 展开状态提交后才安装采样器。此时显示刷新还要等主运行循环回到系统。
        DispatchQueue.main.async { [weak self, weak collapsed] in
            self?.startSampling(id: id, shell: collapsed, baseline: baseline)
        }
    }

    func contentReady() {
        guard var trace, trace.animationStarted, !trace.contentResolved else { return }
        trace.contentResolved = true
        self.trace = trace
        emit(.contentReady, for: trace)
        finishIfComplete()
    }

    func cancel() {
        if let trace, trace.recognized {
            if trace.animationStarted { emitMissingStages(for: trace) }
            emit(.cancelled, for: trace)
        }
        stop()
    }

    private func startSampling(id: UInt64, shell: NSView?, baseline: CGSize?) {
        guard trace?.id == id, trace?.animationStarted == true else { return }
        timeout = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.resolveMissingStages(id: id)
        }

        guard trace?.frameResolved == false else { return }
        guard let shell, shell.window?.isVisible == true, !shell.isHiddenOrHasHiddenAncestor,
              let baseline, baseline.width > 0, baseline.height > 0 else {
            resolveFrame(as: .firstFrameUnavailable)
            return
        }
        self.shell = shell
        collapsedSize = baseline
        let target = DisplayTarget()
        target.timing = self
        let link = shell.displayLink(target: target, selector: #selector(DisplayTarget.sample(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func sampleFrame(on link: CADisplayLink) {
        guard displayLink === link else { return }
        guard let shell, let window = shell.window, window.isVisible,
              !NSApp.isHidden, !shell.isHiddenOrHasHiddenAncestor else {
            resolveFrame(as: .firstFrameUnavailable)
            return
        }
        guard window.occlusionState.contains(.visible) else { return }
        // 只认呈现层的尺寸。模型层变宽可能还没有进入显示刷新。
        observePresentationSize(shell.layer?.presentation()?.bounds.size, relativeTo: collapsedSize)
    }

    func observePresentationSize(_ displayedSize: CGSize?, relativeTo baseline: CGSize) {
        guard let displayedSize, displayedSize.width.isFinite, displayedSize.height.isFinite,
              displayedSize.width > baseline.width + 0.5 || displayedSize.height > baseline.height + 0.5 else { return }
        resolveFrame(as: .firstFrame)
    }

    private func resolveFrame(as stage: Stage) {
        guard var trace, trace.animationStarted, !trace.frameResolved else { return }
        trace.frameResolved = true
        self.trace = trace
        emit(stage, for: trace)
        stopSampling()
        finishIfComplete()
    }

    private func resolveMissingStages(id: UInt64) {
        guard let trace, trace.id == id else { return }
        emitMissingStages(for: trace)
        stop()
    }

    private func emitMissingStages(for trace: Trace) {
        if !trace.frameResolved { emit(.firstFrameUnavailable, for: trace) }
        if !trace.contentResolved { emit(.contentUnavailable, for: trace) }
    }

    private func finishIfComplete() {
        if let trace, trace.frameResolved && trace.contentResolved { stop() }
    }

    private func stopSampling() {
        displayLink?.invalidate()
        displayLink = nil
        shell = nil
    }

    private func stop() {
        stopSampling()
        timeout?.cancel()
        timeout = nil
        trace = nil
    }

    private func emit(_ stage: Stage, for trace: Trace, at time: TimeInterval? = nil) {
        let elapsed = max(0, (time ?? uptime()) - trace.start)
        sink(Sample(expansion: trace.id, source: trace.source, stage: stage, milliseconds: elapsed * 1_000))
    }
}
