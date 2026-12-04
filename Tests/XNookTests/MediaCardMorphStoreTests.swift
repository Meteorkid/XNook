import CoreGraphics
import XCTest
@testable import XNook

@MainActor
final class MediaCardMorphStoreTests: XCTestCase {
    func testMediaTransitionUsesEachWholeCardFrameAsTheOrigin() {
        let store = PanelCardMorphStore()
        let overviewCard = CGRect(x: 12, y: 30, width: 240, height: 184)
        let detailCard = CGRect(x: 6, y: 8, width: 420, height: 262)
        store.frames = [false: overviewCard, true: detailCard]

        store.beginTransition(toDetail: true)
        XCTAssertEqual(store.source(forDetail: true), overviewCard)
        XCTAssertNil(store.source(forDetail: false))

        store.beginTransition(toDetail: false)
        XCTAssertEqual(store.source(forDetail: false), detailCard)
        XCTAssertNil(store.source(forDetail: true))
    }

    func testMissingOriginOrNonMediaSelectionDoesNotReuseAnEarlierMorph() {
        let store = PanelCardMorphStore()
        store.frames[false] = CGRect(x: 12, y: 30, width: 240, height: 184)
        store.beginTransition(toDetail: true)
        XCTAssertNotNil(store.morph)

        store.beginTransition(toDetail: false)
        XCTAssertNil(store.morph)

        store.beginTransition(toDetail: true)
        XCTAssertNotNil(store.morph)
        store.beginTransition(toDetail: nil)
        XCTAssertNil(store.morph)
    }
}
