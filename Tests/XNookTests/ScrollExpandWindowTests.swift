import AppKit
import XCTest
@testable import XNook

@MainActor
final class ScrollExpandWindowTests: XCTestCase {
    func testLocalScrollExpandsOnFirstQualifyingChange() throws {
        try withVisibleWindow { window, received in
            // 窗口可能从 changed 才开始收到同一次手势。本地入口应在这一帧通知正文。
            let firstChange = try scrollEvent(wheel: -3, phase: .changed)
            XCTAssertEqual(firstChange.phase, .changed)
            window.sendEvent(firstChange)
            XCTAssertEqual(received(), 1)

            window.sendEvent(try scrollEvent(wheel: -5, phase: .changed))
            XCTAssertEqual(received(), 1)

            window.islandState = .expanded
            window.sendEvent(try scrollEvent(wheel: -5, phase: .changed))
            window.islandState = .collapsed
            window.sendEvent(try scrollEvent(wheel: -5, phase: .changed))
            XCTAssertEqual(received(), 1)

            window.sendEvent(try scrollEvent(wheel: -3, phase: .began))
            XCTAssertEqual(received(), 2)
        }
    }

    func testGlobalScrollExpandsOnFirstQualifyingChange() throws {
        try withVisibleWindow { window, received in
            // isVisible 先于 WindowServer 的窗口列表更新。在送入事件前完成独立窗口注册。
            let deadline = ProcessInfo.processInfo.systemUptime + 0.5
            while !window.isFrontmostIslandWindow(), ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01))
            }
            XCTAssertTrue(window.isFrontmostIslandWindow(), "测试窗口应已出现在 WindowServer 的窗口列表")

            XCTAssertTrue(window.handleIslandScroll(try scrollEvent(wheel: -3, phase: .changed)))
            XCTAssertEqual(received(), 1)
        }
    }

    func testGlobalScrollFiltersUpwardMovementAndInertia() throws {
        try withVisibleWindow { window, received in
            let momentum = try scrollEvent(wheel: -8, phase: .changed, momentum: .continuous)
            XCTAssertEqual(momentum.momentumPhase, .changed)
            XCTAssertFalse(window.handleIslandScroll(momentum))
            XCTAssertEqual(received(), 0)

            XCTAssertFalse(window.handleIslandScroll(try scrollEvent(wheel: 8, phase: .changed)))
            XCTAssertEqual(received(), 0)
        }
    }

    private func withVisibleWindow(
        _ test: (NotchWindow, () -> Int) throws -> Void
    ) throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("与隔离 UI 验证一起运行，不要求普通单元测试连接 WindowServer")
        }
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let suite = "XNookTests.ScrollExpandWindow.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(true, forKey: "scrollDownToExpandPanel")

        let point = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        let window = NotchWindow(pointerLocation: { point }, defaults: defaults,
                                 markVisible: {}, onExplicitShow: {})
        NSWorkspace.shared.notificationCenter.removeObserver(window)
        window.setFrame(CGRect(x: point.x - 80, y: point.y - 20, width: 160, height: 40), display: false)
        // 空的透明测试窗口远离实际小岛，不抢焦点。合成事件只交给这个实例。
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()

        var received = 0
        let observer = NotificationCenter.default.addObserver(forName: .xnookScrollDown,
                                                             object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { received += 1 }
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            window.close()
            defaults.removePersistentDomain(forName: suite)
        }
        XCTAssertTrue(window.isVisible)
        try test(window, { received })
    }

    private func scrollEvent(
        wheel: Int32, phase: CGScrollPhase, momentum: CGMomentumScrollPhase = .none
    ) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                          wheelCount: 2, wheel1: wheel, wheel2: 0, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum.rawValue))
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }
}
