import AppKit

/// 让轻滑的多个小增量在同一次触控板手势内合并。
struct ScrollExpandGesture {
    private enum State {
        case idle
        case tracking(down: CGFloat, horizontal: CGFloat)
        case suppressed
    }

    private static let threshold: CGFloat = 2
    private static let verticalRatio: CGFloat = 1.3
    private var state = State.idle

    mutating func handle(
        deltaX: CGFloat,
        downDelta: CGFloat,
        isPrecise: Bool,
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        canTrigger: () -> Bool = { true }
    ) -> Bool {
        guard isPrecise, deltaX.isFinite, downDelta.isFinite else { return false }
        if !momentumPhase.isEmpty || !phase.intersection([.ended, .cancelled]).isEmpty {
            suppressUntilNextGesture()
            return false
        }
        if phase.contains(.mayBegin) {
            if case .tracking = state { suppressUntilNextGesture() }
            else { reset() }
            return false
        }

        let clearlyVertical = downDelta > Self.threshold && downDelta > abs(deltaX) * Self.verticalRatio
        if phase.isEmpty {
            // 没有手势边界的精确滚动只能按单次事件判断。
            guard case .idle = state else { return false }
            return clearlyVertical && canTrigger()
        }

        if phase.contains(.began) {
            state = .tracking(down: 0, horizontal: 0)
        }
        // 鼠标进入命中区时，窗口可能从 changed 才收到事件。沿用旧版的单帧门槛。
        if case .idle = state, phase.contains(.changed), clearlyVertical, canTrigger() {
            suppressUntilNextGesture()
            return true
        }
        guard phase.contains(.began) || phase.contains(.changed),
              case let .tracking(down, horizontal) = state else { return false }

        let nextDown = max(0, down + downDelta)
        let nextHorizontal = horizontal + abs(deltaX)
        guard nextDown.isFinite, nextHorizontal.isFinite else {
            reset()
            return false
        }
        state = .tracking(down: nextDown, horizontal: nextHorizontal)
        guard downDelta > 0, nextDown >= Self.threshold,
              nextDown > nextHorizontal * Self.verticalRatio, canTrigger() else { return false }
        suppressUntilNextGesture()
        return true
    }

    mutating func reset() {
        state = .idle
    }

    mutating func leaveHitRegion(isNewGesture: Bool) {
        if isNewGesture { reset() }
        else if case .tracking = state { reset() }
    }

    mutating func suppressUntilNextGesture() {
        state = .suppressed
    }
}
