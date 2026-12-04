import AppKit
import XCTest
@testable import XNook

@MainActor
final class PanelExpansionTimingTests: XCTestCase {
    func testScrollUsesFirstPositiveDownEventAndLogsOnlyRecognizedGestures() throws {
        let fixture = Fixture()
        fixture.timing.receiveScroll(try scroll(wheel: 2, phase: .began), at: 9)
        fixture.timing.receiveScroll(try scroll(wheel: -1, phase: .changed), at: 10)
        fixture.timing.receiveScroll(try scroll(wheel: -3, phase: .changed), at: 10.009)
        XCTAssertTrue(fixture.samples.isEmpty)

        fixture.now = 10.010
        fixture.timing.recognizeSwipe()
        fixture.timing.recognizeSwipe()
        fixture.now = 10.025
        fixture.timing.animationStarting(in: nil, reduceMotion: false)
        fixture.timing.animationStarting(in: nil, reduceMotion: false)

        XCTAssertEqual(fixture.stages, [.firstDown, .recognized, .animationStart])
        XCTAssertEqual(fixture.samples[0].milliseconds, 0, accuracy: 0.001)
        XCTAssertEqual(fixture.samples[1].milliseconds, 10, accuracy: 0.001)
        XCTAssertEqual(fixture.samples[2].milliseconds, 25, accuracy: 0.001)
        XCTAssertEqual(Set(fixture.samples.map(\.expansion)).count, 1)
        XCTAssertEqual(fixture.samples.last?.source, .scroll)
        fixture.timing.cancel()
    }

    func testFrameAndContentTimingAreIndependentAndReportedOnce() throws {
        let fixture = Fixture()
        fixture.timing.receiveScroll(try scroll(wheel: -3, phase: .began), at: fixture.now)
        fixture.timing.recognizeSwipe()
        fixture.now += 0.011
        fixture.timing.animationStarting(in: nil, reduceMotion: false)
        fixture.now += 0.020
        fixture.timing.contentReady()
        fixture.timing.contentReady()

        let baseline = CGSize(width: 220, height: 35)
        fixture.timing.observePresentationSize(nil, relativeTo: baseline)
        fixture.timing.observePresentationSize(baseline, relativeTo: baseline)
        XCTAssertEqual(fixture.stages, [.firstDown, .recognized, .animationStart, .contentReady])

        fixture.now += 0.010
        let presented = CGSize(width: 230, height: 36)
        fixture.timing.observePresentationSize(presented, relativeTo: baseline)
        fixture.timing.observePresentationSize(presented, relativeTo: baseline)
        fixture.timing.cancel()
        XCTAssertEqual(fixture.stages, [.firstDown, .recognized, .animationStart, .contentReady, .firstFrame])
        XCTAssertEqual(try XCTUnwrap(fixture.samples.last?.milliseconds), 41, accuracy: 0.001)
    }

    func testPointerWithoutVisibleHostRecordsUnavailableFrameWithoutFabricatingOne() async {
        let fixture = Fixture()
        let missingFrame = expectation(description: "原生窗口没有呈现层时记录缺失")
        fixture.onSample = { sample in
            if sample.stage == .firstFrameUnavailable { missingFrame.fulfill() }
        }
        fixture.timing.beginPointerExpansion()
        fixture.now += 0.004
        fixture.timing.animationStarting(in: nil, reduceMotion: true)
        fixture.now += 0.014
        fixture.timing.contentReady()
        await fulfillment(of: [missingFrame], timeout: 1)

        XCTAssertEqual(fixture.stages, [.pointerAction, .reducedMotionStart, .contentReady, .firstFrameUnavailable])
        XCTAssertTrue(fixture.samples.allSatisfy { $0.source == .pointer })
    }

    func testTimeoutReportsMissingContentSeparatelyFromMissingFrame() async {
        let fixture = Fixture()
        let missingContent = expectation(description: "超时未收到正文布局")
        fixture.onSample = { sample in
            if sample.stage == .contentUnavailable { missingContent.fulfill() }
        }
        fixture.timing.beginPointerExpansion()
        fixture.timing.animationStarting(in: nil, reduceMotion: false)
        await fulfillment(of: [missingContent], timeout: 4)

        XCTAssertEqual(fixture.stages, [.pointerAction, .animationStart, .firstFrameUnavailable, .contentUnavailable])
        fixture.timing.contentReady()
        XCTAssertEqual(fixture.samples.count, 4)
    }

    func testEndingUnrecognizedScrollDoesNotLeakTimeIntoNextGesture() throws {
        let fixture = Fixture()
        fixture.timing.receiveScroll(try scroll(wheel: -1, phase: .began), at: 1)
        fixture.timing.receiveScroll(try scroll(wheel: 0, phase: .ended), at: 1.1)
        fixture.timing.recognizeSwipe()
        XCTAssertTrue(fixture.samples.isEmpty)

        fixture.now = 2.005
        fixture.timing.receiveScroll(try scroll(wheel: -3, phase: .changed), at: 2)
        fixture.timing.recognizeSwipe()
        XCTAssertEqual(fixture.stages, [.firstDown, .recognized])
        XCTAssertEqual(try XCTUnwrap(fixture.samples.last?.milliseconds), 5, accuracy: 0.001)
        fixture.timing.cancel()
    }

    func testLeavingHitRegionDiscardsOnlyAnUnrecognizedSwipe() throws {
        let fixture = Fixture()
        fixture.timing.receiveScroll(try scroll(wheel: -1, phase: .began), at: 9)
        fixture.timing.discardPendingSwipe()
        fixture.timing.recognizeSwipe()
        XCTAssertTrue(fixture.samples.isEmpty)

        fixture.timing.receiveScroll(try scroll(wheel: -3, phase: .changed), at: 10)
        fixture.timing.recognizeSwipe()
        fixture.timing.discardPendingSwipe()
        fixture.timing.animationStarting(in: nil, reduceMotion: false)
        XCTAssertEqual(fixture.stages, [.firstDown, .recognized, .animationStart])
        fixture.timing.cancel()
    }

    func testCancellationDoesNotLetOldSamplingMarkNewExpansion() async {
        let fixture = Fixture()
        fixture.timing.beginPointerExpansion()
        fixture.now += 0.006
        fixture.timing.animationStarting(in: nil, reduceMotion: false)
        fixture.timing.cancel()

        fixture.now += 0.010
        fixture.timing.beginPointerExpansion()
        // 让旧状态排队的采样启动一次。新状态在动画开始前不应收到旧记录。
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }

        XCTAssertEqual(fixture.stages, [
            .pointerAction, .animationStart, .firstFrameUnavailable, .contentUnavailable, .cancelled,
            .pointerAction
        ])
        XCTAssertEqual(fixture.samples.last?.expansion, 2)
        fixture.timing.cancel()
    }

    private func scroll(wheel: Int32, phase: CGScrollPhase) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                         wheel1: wheel, wheel2: 0, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    @MainActor
    private final class Fixture {
        var now: TimeInterval = 10
        var samples = [PanelExpansionTiming.Sample]()
        var onSample: ((PanelExpansionTiming.Sample) -> Void)?
        lazy var timing = PanelExpansionTiming(uptime: { [weak self] in self?.now ?? 0 },
                                               sink: { [weak self] sample in
            self?.samples.append(sample)
            self?.onSample?(sample)
        })
        var stages: [PanelExpansionTiming.Stage] { samples.map(\.stage) }
    }
}
