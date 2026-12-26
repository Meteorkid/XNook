import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class CollapsedMediaMotionTests: XCTestCase {
    func testNativePillFreezesWithCaptionsAndRestartsWhenMusicResumes() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("需要 XNOOK_RENDER_UI=1 和原生离屏窗口")
        }
        _ = NSApplication.shared
        let size = NSSize(width: 176, height: 36)
        func pill(playing: Bool, captions: Bool) -> some View {
            let motion = CollapsedMediaMotion(canAnimate: true, isPlaying: playing, waitingForSource: false,
                captionVisible: captions, captionFresh: captions, captionPaused: !playing)
            return CollapsedPillView(isExpanded: false, isPlaying: motion.animateIndicator,
                albumArt: nil, albumArtData: nil, artworkVersion: 0, gifData: nil,
                containerWidth: size.width, containerHeight: size.height, onTap: {})
                .frame(width: size.width, height: size.height)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
        }
        let host = NSHostingView(rootView: pill(playing: false, captions: false))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func frame(_ name: String) throws -> Data {
            RunLoop.main.run(until: Date().addingTimeInterval(0.13))
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            if let folder = ProcessInfo.processInfo.environment["XNOOK_UI_EVIDENCE_DIR"] {
                let dir = URL(fileURLWithPath: folder, isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try png.write(to: dir.appendingPathComponent("pill-\(name).png"))
            }
            return png
        }
        let idle = try frame("idle")
        host.rootView = pill(playing: true, captions: false)
        XCTAssertNotEqual(try frame("playing"), idle)
        host.rootView = pill(playing: false, captions: true)
        for index in 1...4 { XCTAssertEqual(try frame("paused-\(index)"), idle) }
        host.rootView = pill(playing: true, captions: true)
        XCTAssertNotEqual(try frame("resumed"), idle)
        XCTAssertFalse(window.isVisible)
    }

    func testCaptionsNeverStartAudioMotionDuringPauseOrSourceWait() {
        for fresh in [false, true] {
            for paused in [false, true] {
                for waiting in [false, true] {
                    let motion = CollapsedMediaMotion(canAnimate: true, isPlaying: false, waitingForSource: waiting,
                        captionVisible: true, captionFresh: fresh, captionPaused: paused)
                    XCTAssertFalse(motion.animateIndicator, "fresh=\(fresh) paused=\(paused) waiting=\(waiting)")
                    XCTAssertEqual(motion.scrollTicker, fresh && !paused && !waiting)
                }
            }
        }
    }

    func testPlaybackStartsOnlyInAnActivePillAndWaitingTextIsStatic() {
        for visible in [false, true] {
            for playing in [false, true] {
                for waiting in [false, true] {
                    let motion = CollapsedMediaMotion(canAnimate: visible, isPlaying: playing, waitingForSource: waiting,
                        captionVisible: false, captionFresh: false, captionPaused: false)
                    let active = visible && playing && !waiting
                    XCTAssertEqual(motion.animateIndicator, active)
                    XCTAssertEqual(motion.scrollTicker, active)
                }
            }
        }
    }
}
