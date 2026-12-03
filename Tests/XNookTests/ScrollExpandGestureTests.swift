import AppKit
import XCTest
@testable import XNook

final class ScrollExpandGestureTests: XCTestCase {
    func testGentleSwipeTriggersFromAccumulatedMovementWithoutWaitingForEnd() {
        var gesture = ScrollExpandGesture()
        XCTAssertFalse(gesture.handle(deltaX: 0.1, downDelta: 0.75, isPrecise: true, phase: .began, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 0.75, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0.1, downDelta: 0.75, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 5, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 5, isPrecise: true, phase: .ended, momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0, downDelta: 2.5, isPrecise: true, phase: .began, momentumPhase: []))
    }

    func testDiagonalSwipeAndReversingDirectionDoNotAccidentallyExpand() {
        var gesture = ScrollExpandGesture()
        XCTAssertFalse(gesture.handle(deltaX: 2, downDelta: 2, isPrecise: true, phase: .began, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: -2, downDelta: 2, isPrecise: true, phase: .changed, momentumPhase: []))

        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1.5, isPrecise: true, phase: .began, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: -1, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0, downDelta: 0.75, isPrecise: true, phase: .changed, momentumPhase: []))
    }

    func testMomentumCancellationAndUnreliableEventsDiscardProgress() {
        var gesture = ScrollExpandGesture()
        for interruption in [NSEvent.Phase.ended, .cancelled, .mayBegin] {
            XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: .began, momentumPhase: []))
            XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 20, isPrecise: true, phase: interruption, momentumPhase: []))
            XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 20, isPrecise: true, phase: .changed, momentumPhase: []))
        }

        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: .began, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 20, isPrecise: true, phase: .changed, momentumPhase: .changed))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 20, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 20, isPrecise: false, phase: .began, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: .nan, isPrecise: true, phase: .began, momentumPhase: []))
    }

    func testFirstEventInsideTheHitRegionCanBeAChangedEvent() {
        var gesture = ScrollExpandGesture()
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: .began, momentumPhase: []))
        gesture.leaveHitRegion(isNewGesture: false)
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1.5, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1.5, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0, downDelta: 3, isPrecise: true, phase: .changed, momentumPhase: []))
        gesture.leaveHitRegion(isNewGesture: false)
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 3, isPrecise: true, phase: .changed, momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0, downDelta: 3, isPrecise: true, phase: .began, momentumPhase: []))
    }

    func testOwnershipCanBeConfirmedOnTheNextFrame() {
        var gesture = ScrollExpandGesture()
        XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 3, isPrecise: true, phase: .began, momentumPhase: [],
                                      canTrigger: { false }))
        XCTAssertTrue(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: .changed, momentumPhase: [],
                                     canTrigger: { true }))
    }

    func testLegacyPhaseLessEventsOnlyUseClearlyVerticalSingleEvent() {
        var gesture = ScrollExpandGesture()
        for _ in 0..<3 {
            XCTAssertFalse(gesture.handle(deltaX: 0, downDelta: 1, isPrecise: true, phase: [], momentumPhase: []))
        }
        XCTAssertFalse(gesture.handle(deltaX: 5, downDelta: 3, isPrecise: true, phase: [], momentumPhase: []))
        XCTAssertTrue(gesture.handle(deltaX: 0.5, downDelta: 3, isPrecise: true, phase: [], momentumPhase: []))
    }
}
