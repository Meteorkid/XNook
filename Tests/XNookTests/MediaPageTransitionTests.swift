import Foundation
import XCTest
@testable import XNook

final class MediaPageTransitionTests: XCTestCase {
    func testSourceStaysVisibleUntilTargetHasBeenMeasured() {
        let overview = CGSize(width: 800, height: 210)
        var transition = MediaPageTransition(toDetail: true, sourceSize: overview, targetWidth: 460)

        XCTAssertEqual(transition.displayedSize, overview)
        XCTAssertEqual(transition.windowSize, overview)

        transition.targetHeight = 327
        XCTAssertEqual(transition.displayedSize, overview)
        XCTAssertEqual(transition.windowSize, CGSize(width: 800, height: 327))

        transition.progress = 0.5
        XCTAssertEqual(transition.displayedSize, CGSize(width: 630, height: 268.5))
        XCTAssertEqual(transition.windowSize, CGSize(width: 800, height: 327))

        transition.progress = 1
        XCTAssertEqual(transition.displayedSize, CGSize(width: 460, height: 327))
    }

    func testReverseWidthAndHeightUseSameProgressAndKeepWindowLargeEnough() {
        let overview = CGSize(width: 640, height: 280)
        let detail = CGSize(width: 460, height: 327)
        var forward = MediaPageTransition(toDetail: true, sourceSize: overview,
                                          targetWidth: detail.width, targetHeight: detail.height)
        var reverse = MediaPageTransition(toDetail: false, sourceSize: detail,
                                          targetWidth: overview.width, targetHeight: overview.height)
        for progress: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            forward.progress = progress
            reverse.progress = 1 - progress
            XCTAssertEqual(forward.displayedSize, reverse.displayedSize)
            XCTAssertEqual(forward.windowSize, CGSize(width: overview.width, height: detail.height))
            XCTAssertEqual(reverse.windowSize, forward.windowSize)
        }
    }

    func testArtworkMeetsBothRealPagesAcrossDifferentWidths() {
        let overviewWidth: CGFloat = 800
        let detailWidth: CGFloat = 460
        let overviewArtwork = CGRect(x: 20, y: 40, width: 100, height: 100)
        let detailArtwork = CGRect(x: 25, y: 12, width: 100, height: 100)
        let source = overviewArtwork.offsetBy(dx: -overviewWidth / 2, dy: 0)
        let destination = detailArtwork.offsetBy(dx: -detailWidth / 2, dy: 0)
        let forward = MediaArtworkTransition(source: source, destination: destination)
        let reverse = MediaArtworkTransition(source: destination, destination: source)

        XCTAssertEqual(forward.frame(progress: 0, panelWidth: overviewWidth), overviewArtwork)
        XCTAssertEqual(forward.frame(progress: 1, panelWidth: detailWidth), detailArtwork)
        XCTAssertEqual(reverse.frame(progress: 0, panelWidth: detailWidth), detailArtwork)
        XCTAssertEqual(reverse.frame(progress: 1, panelWidth: overviewWidth), overviewArtwork)

        for step in 0...20 {
            let progress = CGFloat(step) / 20
            let panelWidth = overviewWidth + (detailWidth - overviewWidth) * progress
            let frame = forward.frame(progress: progress, panelWidth: panelWidth)
            let reversed = reverse.frame(progress: 1 - progress, panelWidth: panelWidth)
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "封面应一直留在面板内")
            XCTAssertLessThanOrEqual(frame.maxX, panelWidth)
            XCTAssertEqual(frame.minX, reversed.minX, accuracy: 0.001)
            XCTAssertEqual(frame.minY, reversed.minY, accuracy: 0.001)
        }
    }

    func testEasingIsSymmetricAndCompletesWithoutOvershooting() {
        let duration = IslandMotion.mediaHeroDuration
        XCTAssertEqual(duration, 0.42)
        XCTAssertEqual(MediaPageTransition.easedProgress(elapsed: -0.1), 0)
        XCTAssertEqual(MediaPageTransition.easedProgress(elapsed: duration / 2), 0.5)
        XCTAssertEqual(MediaPageTransition.easedProgress(elapsed: duration), 1)
        XCTAssertEqual(MediaPageTransition.easedProgress(elapsed: duration + 0.1), 1)

        var previous: CGFloat = 0
        for step in 1...48 {
            let time = duration * Double(step) / 48
            let progress = MediaPageTransition.easedProgress(elapsed: time)
            XCTAssertGreaterThan(progress, previous)
            XCTAssertLessThanOrEqual(progress, 1)
            XCTAssertEqual(progress + MediaPageTransition.easedProgress(elapsed: duration - time), 1, accuracy: 0.001)
            previous = progress
        }
    }
}
