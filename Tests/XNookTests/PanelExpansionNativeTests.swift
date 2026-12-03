import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class PanelExpansionNativeTests: XCTestCase {
    func testNewDownwardScrollCanReopenImmediatelyAfterCollapse() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 执行面板展开离屏验收")
        }
        _ = NSApplication.shared
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0, calendarEventTitles: [])
        defer { fixture.cleanUp() }
        fixture.defaults.set(true, forKey: "reduceMotion")
        fixture.defaults.set(false, forKey: "hoverToExpandPanel")
        fixture.defaults.set(false, forKey: "showLiveCaptions")
        let taskInbox = PendingTaskCoordinator(pending: PendingTaskManager(
            storageURL: fixture.directory.appendingPathComponent("pending.json")), focus: fixture.focus)
        var requestedWidths: [CGFloat] = []
        var usesImmediateDisplay: Bool?
        let panel = NotchContentView(onSizeChange: { width, _, display in
            requestedWidths.append(width)
            usesImmediateDisplay = display
        },
            mediaManager: fixture.media, calendarManager: fixture.calendar, notesManager: fixture.notes,
            trayManager: fixture.tray, focusSessionManager: fixture.focus,
            enabledWidgets: [], taskInbox: taskInbox)
            .defaultAppStorage(fixture.defaults)
        let host = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 900, height: 500),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }

        let deadline = ProcessInfo.processInfo.systemUptime + 2
        while requestedWidths.isEmpty, ProcessInfo.processInfo.systemUptime < deadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(5))
        }
        let collapsedWidth = try XCTUnwrap(requestedWidths.first)
        let reopened = expectation(description: "面板完成收起后立即响应下一次下滑")
        let observer = NotificationCenter.default.addObserver(forName: .islandDidCollapse,
                                                                object: nil, queue: nil) { _ in
            MainActor.assumeIsolated {
                let beforeReopen = requestedWidths.count
                NotificationCenter.default.post(name: .xnookScrollDown, object: nil)
                XCTAssertTrue(requestedWidths.dropFirst(beforeReopen).contains { $0 > collapsedWidth })
                reopened.fulfill()
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let beforeOpen = requestedWidths.count
        NotificationCenter.default.post(name: .xnookScrollDown, object: nil)
        XCTAssertTrue(requestedWidths.dropFirst(beforeOpen).contains { $0 > collapsedWidth })
        XCTAssertEqual(usesImmediateDisplay, false, "下滑在事件回调里只设置窗口几何")
        NotificationCenter.default.post(name: .xnookCollapse, object: nil)
        await fulfillment(of: [reopened], timeout: 3)
    }

    func testOrdinaryExpansionAndCollapseKeepContentAtPanelWidth() async throws {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 执行面板展开离屏验收")
        }
        _ = NSApplication.shared
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            throw XCTSkip("系统已启用减少动态效果，收起时没有保留正文的动画帧")
        }
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0, calendarEventTitles: [])
        defer { fixture.cleanUp() }
        fixture.defaults.set(false, forKey: "reduceMotion")
        fixture.defaults.set(false, forKey: "hoverToExpandPanel")
        fixture.defaults.set(false, forKey: "showLiveCaptions")
        fixture.defaults.set(false, forKey: "showTaskInboxShortcut")

        let taskInbox = PendingTaskCoordinator(pending: PendingTaskManager(
            storageURL: fixture.directory.appendingPathComponent("pending.json")), focus: fixture.focus)
        var requestedSize: CGSize?
        var viewport: CGRect?
        var visibleWidths: [CGFloat] = []
        let panel = NotchContentView(onSizeChange: { width, height, _ in
            requestedSize = CGSize(width: width, height: height)
        },
            mediaManager: fixture.media, calendarManager: fixture.calendar, notesManager: fixture.notes,
            trayManager: fixture.tray, focusSessionManager: fixture.focus,
            enabledWidgets: [.media, .calendar, .tray], taskInbox: taskInbox)
            .defaultAppStorage(fixture.defaults)
            .environment(\.reportsExpandedPanelDebugGeometry, true)
            .coordinateSpace(name: "expandedPanelDebugGeometry")
            .onPreferenceChange(ExpandedPanelDebugGeometryKey.self) { frames in
                viewport = frames["expandedPanelViewport"]
                if let viewport { visibleWidths.append(viewport.width) }
            }
        let host = NSHostingView(rootView: panel)
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 900, height: 500),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }

        func waitUntil(_ check: () -> Bool) async throws {
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            repeat {
                host.layoutSubtreeIfNeeded()
                if check() { return }
                try await Task.sleep(for: .milliseconds(5))
            } while ProcessInfo.processInfo.systemUptime < deadline
            XCTFail("面板没有完成预期的挂载或收起")
        }

        try await waitUntil { requestedSize != nil }
        let collapsedSize = try XCTUnwrap(requestedSize)
        NotificationCenter.default.post(name: .xnookScrollDown, object: nil)
        XCTAssertGreaterThan(try XCTUnwrap(requestedSize?.width), collapsedSize.width)
        try await waitUntil { (viewport?.height ?? 0) > collapsedSize.height && (viewport?.width ?? 0) > collapsedSize.width }
        let expandedWidth = try XCTUnwrap(viewport?.width)
        XCTAssertGreaterThan(expandedWidth, collapsedSize.width)

        NotificationCenter.default.post(name: .xnookCollapse, object: nil)
        try await waitUntil { viewport == nil }
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(visibleWidths.isEmpty)
        for width in visibleWidths {
            XCTAssertEqual(width, expandedWidth, accuracy: 0.5, "普通展开与收起不能用药丸宽度裁切正文")
        }
        #else
        throw XCTSkip("面板几何探针只在 Debug 构建可用")
        #endif
    }
}
