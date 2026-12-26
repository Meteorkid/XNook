import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class PanelExpansionNativeTests: XCTestCase {
    func testPinnedControlsStayInsideActualPillAndDoNotOverwriteSmallDimensions() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("需要真实胶囊离屏几何测量")
        }
        _ = NSApplication.shared
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        for (width, height) in [(40.0, 8.0), (60.0, 24.0), (180.0, 32.0), (276.0, 40.0)] {
            var options = original
            options["islandWidth"] = width
            options["islandHeight"] = height
            UserDefaults.standard.setVolatileDomain(options, forName: UserDefaults.argumentDomain)
            let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0, mediaHasContent: false, calendarEventTitles: [])
            defer { fixture.cleanUp() }
            fixture.defaults.set(false, forKey: "showLyrics")
            fixture.defaults.set(false, forKey: "showTickerLine")
            fixture.defaults.set(false, forKey: "showLiveCaptions")
            fixture.defaults.set(false, forKey: "hoverToExpandPanel")
            let plugins = PanelPluginStore(defaults: fixture.defaults)
            for kind in PanelPluginKind.allCases {
                try plugins.perform(.save(.sample(kind, now: .now)), expecting: plugins.library)
            }
            try plugins.perform(.pin(.builtin(.dualClock), true), expecting: plugins.library)
            var frames: [String: CGRect] = [:]
            let content = NotchContentView(mediaManager: fixture.media, calendarManager: fixture.calendar,
                notesManager: fixture.notes, trayManager: fixture.tray, focusSessionManager: fixture.focus,
                taskInbox: PendingTaskCoordinator(pending: PendingTaskManager(
                    storageURL: fixture.directory.appendingPathComponent("pending.json")), focus: fixture.focus),
                pluginStore: plugins)
                .defaultAppStorage(fixture.defaults)
                .environment(\.reportsExpandedPanelDebugGeometry, true)
                .coordinateSpace(name: "expandedPanelDebugGeometry")
                .onPreferenceChange(ExpandedPanelDebugGeometryKey.self) { frames = $0 }
            let host = NSHostingView(rootView: content)
            let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 640, height: 160),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            for kind in PanelPluginKind.allCases {
                let id = PanelPluginWorkID.builtin(kind)
                try plugins.perform(.pin(id, true), expecting: plugins.library)
                for _ in 0..<5 {
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.025))
                }
                let pill = try XCTUnwrap(frames["collapsedPillBounds"])
                let button = try XCTUnwrap(frames["pluginLineButton"])
                let text = try XCTUnwrap(frames["pluginPinned-" + id.rawValue])
                XCTAssertGreaterThanOrEqual(button.width, 112)
                XCTAssertGreaterThanOrEqual(button.minY - pill.minY, 32)
                XCTAssertTrue(pill.insetBy(dx: -0.5, dy: -0.5).contains(button), "pill=\(pill), button=\(button)")
                XCTAssertTrue(button.insetBy(dx: -0.5, dy: -0.5).contains(text))
                XCTAssertEqual(UserDefaults.standard.double(forKey: "islandWidth"), width)
                XCTAssertEqual(UserDefaults.standard.double(forKey: "islandHeight"), height)
            }
            XCTAssertFalse(window.isVisible)
        }
    }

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
        var sizeUpdates: [(width: CGFloat, synchronousDisplay: Bool)] = []
        var viewport: CGRect?
        var visibleWidths: [CGFloat] = []
        let panel = NotchContentView(onSizeChange: { width, height, display in
            requestedSize = CGSize(width: width, height: height)
            sizeUpdates.append((width, display))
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
        let expandedUpdates = sizeUpdates.filter { $0.width > collapsedSize.width }
        XCTAssertFalse(expandedUpdates.isEmpty)
        XCTAssertTrue(expandedUpdates.allSatisfy { !$0.synchronousDisplay },
                      "展开和正文适配都应让 AppKit 在常规绘制周期更新")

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

    func testExpansionMorphMaintainsTheScreenCenter() async throws {
        try await verifyExpansion()
    }

    func testLocalScrollAnimationStartBudget() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_MEASURE_SCROLL"] == "1" else {
            throw XCTSkip("设置 XNOOK_RENDER_UI=1 XNOOK_MEASURE_SCROLL=1 采样本地合成滚动")
        }
        try await verifyExpansion(measureScrolls: true)
    }

    func testLocalScrollWithPinnedClockAndBothPluginsInOverview() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_MEASURE_SCROLL"] == "1" else {
            throw XCTSkip("需要启用合成下滑计时")
        }
        try await verifyExpansion(measureScrolls: true, plugins: [.dualClock, .countdown])
    }

    func testLocalScrollWithPinnedCPUAndAllOfficialWorks() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_MEASURE_SCROLL"] == "1" else {
            throw XCTSkip("需要启用合成下滑计时")
        }
        try await verifyExpansion(measureScrolls: true, plugins: PanelPluginKind.allCases)
    }

    private func verifyExpansion(measureScrolls: Bool = false, plugins kinds: [PanelPluginKind] = []) async throws {
        let withPlugins = !kinds.isEmpty
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证原生居中展开")
        }
        _ = NSApplication.shared
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            throw XCTSkip("系统已启用减少动态效果，无法采样展开中间帧")
        }
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0, calendarEventTitles: [])
        defer { fixture.cleanUp() }
        fixture.defaults.set(false, forKey: "reduceMotion")
        fixture.defaults.set(false, forKey: "hoverToExpandPanel")
        fixture.defaults.set(false, forKey: "showLiveCaptions")
        fixture.defaults.set(620.0, forKey: "panelWidth")
        fixture.defaults.set(false, forKey: "panelAutoSize")
        fixture.defaults.set(true, forKey: "scrollDownToExpandPanel")

        let plugins = PanelPluginStore(defaults: fixture.defaults)
        if withPlugins {
            fixture.defaults.set(false, forKey: "showTickerLine")
            fixture.defaults.set(false, forKey: "showLyrics")
            for kind in kinds {
                let id = PanelPluginWorkID.builtin(kind)
                try plugins.perform(.save(.sample(kind, now: .now)), expecting: plugins.library)
                try plugins.perform(.overview(id, true), expecting: plugins.library)
            }
            let pinned: PanelPluginKind = kinds.contains(.cpu) ? .cpu : .dualClock
            try plugins.perform(.pin(.builtin(pinned), true), expecting: plugins.library)
        }
        let screen = NSScreen.main?.frame
        let window = NotchWindow(pointerLocation: {
            guard let screen else { return .zero }
            return CGPoint(x: screen.midX, y: screen.maxY - 2)
        }, defaults: fixture.defaults, markVisible: {}, onExplicitShow: {})
        NSWorkspace.shared.notificationCenter.removeObserver(window)
        defer { window.tearDown() }
        let container = try XCTUnwrap(window.contentView)
        var requestedWidth: CGFloat?
        let taskInbox = PendingTaskCoordinator(pending: PendingTaskManager(
            storageURL: fixture.directory.appendingPathComponent("pending.json")), focus: fixture.focus)
        let view = NotchContentView(onSizeChange: { [weak window] width, height, display in
            requestedWidth = width
            window?.resizeToFit(contentWidth: width, contentHeight: height, display: display)
        }, mediaManager: fixture.media, calendarManager: fixture.calendar, notesManager: fixture.notes,
            trayManager: fixture.tray, focusSessionManager: fixture.focus, enabledWidgets: [.media, .calendar, .tray],
            taskInbox: taskInbox, pluginStore: plugins)
            .defaultAppStorage(fixture.defaults)
        let host = NotchHostingView(rootView: view)
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []
        container.addSubview(host)
        defer { host.removeFromSuperview() }

        func findShell(in view: NSView) -> IslandSwitchBackgroundHost? {
            if let shell = view as? IslandSwitchBackgroundHost { return shell }
            return view.subviews.lazy.compactMap { findShell(in: $0) }.first
        }
        let mountDeadline = ProcessInfo.processInfo.systemUptime + 2
        while (!window.isCollapsedPreviewReady || findShell(in: host) == nil),
              ProcessInfo.processInfo.systemUptime < mountDeadline {
            container.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(window.isCollapsedPreviewReady)
        let shell = try XCTUnwrap(findShell(in: host))
        func screenFrame() -> CGRect {
            window.convertToScreen(shell.convert(shell.bounds, to: nil))
        }
        let source = screenFrame()
        XCTAssertGreaterThan(source.width, 0)
        if withPlugins {
            XCTAssertGreaterThanOrEqual(source.height, IslandSizeCalculator.collapsedShapeHeight + 21)
            XCTAssertEqual(plugins.library.overview.count, kinds.count)
        }

        if measureScrolls {
            // 只发给本进程的透明测试窗口，事件返回后立刻退出，避免下一帧获取键盘焦点。
            guard screen != nil else { throw XCTSkip("本地合成滚动需要可用屏幕") }
            window.ignoresMouseEvents = true
            window.alphaValue = 0
            for run in 1...5 {
                if run > 1 {
                    NotificationCenter.default.post(name: .xnookCollapse, object: nil)
                    let deadline = ProcessInfo.processInfo.systemUptime + 4
                    while !window.isCollapsedPreviewReady, ProcessInfo.processInfo.systemUptime < deadline {
                        container.layoutSubtreeIfNeeded()
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    XCTAssertTrue(window.isCollapsedPreviewReady)
                }
                var samples: [PanelExpansionTiming.Sample] = []
                window.expansionTiming = PanelExpansionTiming(sink: { samples.append($0) })
                window.orderFrontRegardless()
                let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                                  wheelCount: 2, wheel1: -3, wheel2: 0, wheel3: 0))
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(CGScrollPhase.began.rawValue))
                window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: event)))
                window.orderOut(nil)
                let recognition = try XCTUnwrap(samples.first { $0.stage == .recognized })
                let start = try XCTUnwrap(samples.first { $0.stage == .animationStart })
                XCTAssertEqual(start.source, .scroll)
                XCTAssertEqual(recognition.expansion, start.expansion)
                print("Synthetic local scroll run=\(run) recognizedMS=\(recognition.milliseconds) animationStartMS=\(start.milliseconds) plugins=\(withPlugins) count=\(kinds.count)")
                XCTAssertLessThanOrEqual(start.milliseconds, 37)
            }
            return
        }

        NotificationCenter.default.post(name: .xnookScrollDown, object: nil)
        let destinationWidth = try XCTUnwrap(requestedWidth)
        XCTAssertGreaterThan(destinationWidth, source.width + 10)
        // 原生窗口已加宽并左移，药丸自身应留在屏幕中点，不能随窗口左边移动。
        XCTAssertEqual(screenFrame().midX, source.midX, accuracy: 1)

        var sampledIntermediateFrame = false
        var frame = screenFrame()
        let animationDeadline = ProcessInfo.processInfo.systemUptime + 2
        while frame.width < destinationWidth - 1, ProcessInfo.processInfo.systemUptime < animationDeadline {
            try await Task.sleep(for: .milliseconds(5))
            frame = screenFrame()
            XCTAssertEqual(frame.midX, source.midX, accuracy: 1)
            if frame.width > source.width + 1, frame.width < destinationWidth - 1 {
                sampledIntermediateFrame = true
            }
        }
        XCTAssertTrue(sampledIntermediateFrame, "必须采到展开中的实际原生背景尺寸")
        XCTAssertGreaterThanOrEqual(frame.width, destinationWidth - 1)
        XCTAssertFalse(window.isVisible)
    }
}
