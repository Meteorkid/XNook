import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class TaskInboxPreviewTests: XCTestCase {
    func testQuickCaptureModesInBothLanguagesAndAppearances() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证快速记录")
        }
        _ = NSApplication.shared
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(PendingTaskTestStorage()), focus: fixture.focus)
        await inbox.prepare()
        let active = try XCTUnwrap(fixture.focus.start(title: "整理访谈资料 · Review the manuscript, data and files"))
        let capture = QuickCapture()
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let output = WorkflowPreviewEvidence.directory.appendingPathComponent("capture")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for language in ["zh", "en"] {
            var arguments = original
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for scheme in [ColorScheme.dark, .light] {
                for kind in QuickCapture.Kind.allCases {
                    capture.kind = kind
                    switch kind {
                    case .task: capture.text = "整理明天的会议提纲"
                    case .note: capture.text = "讨论纪要\n下周跟进设计稿和体验反馈。"
                    case .link:
                        capture.text = "https://example.com/design"
                        capture.linkTitle = "设计参考"
                        capture.linkTaskID = active.id
                    }
                    let suffix = "\(kind)-\(language)-\(scheme == .dark ? "dark" : "light").png"
                    try render(QuickCaptureView(capture: capture, inbox: inbox, resources: resources),
                        size: CGSize(width: 340, height: 254), scheme: scheme, defaults: fixture.defaults,
                        path: output.appendingPathComponent(suffix), controls: ["captureKinds", "captureInput", "captureSave"]
                            + (kind == .link ? ["captureDestination"] : []))
                }
            }
        }
        XCTAssertTrue(inbox.visibleTasks.isEmpty)
        XCTAssertEqual(fixture.focus.activeSession, active)
    }

    func testDropChoiceAndTrayUndoRenderWithLongNames() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证文件去向与撤销")
        }
        _ = NSApplication.shared
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 2)
        defer { fixture.cleanUp() }
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        let first = try XCTUnwrap(fixture.tray.files.first)
        fixture.tray.removeFile(first)
        _ = fixture.focus.start(title: "评审手稿 · Review the final manuscript and supporting files")
        let files = ["实验附录 · Supplementary materials for review.pdf", "摘要.md"]
        XCTAssertTrue(resources.handleFileDrop(files.map { NSItemProvider(object: fixture.directory.appendingPathComponent($0) as NSURL) }))
        for _ in 0..<300 where resources.fileDrop?.files.isEmpty == true && resources.fileDrop?.error == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(resources.fileDrop?.files.map(\.name), files)
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let output = WorkflowPreviewEvidence.directory.appendingPathComponent("file-actions")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for language in ["zh", "en"] {
            var arguments = original
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for scheme in [ColorScheme.dark, .light] {
                let suffix = "\(language)-\(scheme == .dark ? "dark" : "light").png"
                try render(FileDropChoiceView(resources: resources), size: CGSize(width: 300, height: 220),
                    scheme: scheme, defaults: fixture.defaults, path: output.appendingPathComponent("choice-" + suffix),
                    controls: ["dropCancel", "dropToTray", "dropToTask"])
                for width in [160, 252] {
                    try render(TrayWidgetView(trayManager: fixture.tray, availableHeight: 112),
                        size: CGSize(width: width, height: 112), scheme: scheme, defaults: fixture.defaults,
                        path: output.appendingPathComponent("tray-\(width)-" + suffix), controls: ["trayHeaderTitle", "trayUndoRemoval"])
                }
            }
        }
        XCTAssertTrue(fixture.focus.end())
        try render(FileDropChoiceView(resources: resources), size: CGSize(width: 300, height: 260),
            scheme: .dark, defaults: fixture.defaults, path: output.appendingPathComponent("changed-task.png"),
            controls: ["dropCancel", "dropToTray", "dropToTask", "dropMessage"])
        resources.cancelFileDrop()
        XCTAssertTrue(fixture.tray.undoRemoval())
        XCTAssertEqual(fixture.tray.files.first?.id, first.id)
    }

    func testTrayPinReleasesOnlyItsOwnInteractionOnExit() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证托盘图钉动作")
        }
        _ = NSApplication.shared
        var interactions: [Bool] = []
        var trigger: (() -> Void)?
        let button = TrayDetailPinButton { interactions.append($0) }
            .buttonStyle(TrayPinTestStyle { trigger = $0 })
        let host = NSHostingView(rootView: AnyView(button))
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 40, height: 40),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        func settle() {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        settle()
        try XCTUnwrap(trigger)()
        settle()
        XCTAssertEqual(interactions, [true])
        try XCTUnwrap(trigger)()
        settle()
        host.rootView = AnyView(EmptyView())
        settle()
        XCTAssertEqual(interactions, [true, false], "已解锁时退出不应重复释放")
        trigger = nil
        host.rootView = AnyView(button)
        settle()
        try XCTUnwrap(trigger)()
        settle()
        host.rootView = AnyView(EmptyView())
        settle()
        XCTAssertEqual(interactions, [true, false, true, false], "仍固定时退出必须恢复自动收起")
        XCTAssertFalse(window.isVisible)
    }

    func testTrayPinFitsBesideUndoAndAppearsOnlyInActiveDetail() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证托盘图钉布局")
        }
        _ = NSApplication.shared
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 1)
        defer { fixture.cleanUp() }
        let output = WorkflowPreviewEvidence.directory.appendingPathComponent("tray-pin")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let detail = TrayWidgetView(trayManager: fixture.tray, isDetail: true, onInteractionChanged: { _ in })
        for language in ["zh", "en"] {
            var arguments = original
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for width in [CGFloat(120), 420] {
                let size = CGSize(width: width, height: 156)
                let suffix = "\(language)-\(Int(width)).png"
                try render(detail, size: size, scheme: .light, defaults: fixture.defaults,
                    path: output.appendingPathComponent("populated-" + suffix), controls: ["trayHeaderTitle", "trayKeepOpen"])
                fixture.tray.removeFile(try XCTUnwrap(fixture.tray.files.first))
                XCTAssertTrue(fixture.tray.files.isEmpty)
                try render(detail, size: size, scheme: .dark, defaults: fixture.defaults,
                    path: output.appendingPathComponent("empty-" + suffix),
                    controls: ["trayHeaderTitle", "trayUndoRemoval", "trayKeepOpen", "expandedPanelTrayDropZone"])
                XCTAssertTrue(fixture.tray.undoRemoval())
            }
        }
        for isDetail in [false, true] {
            let tray = TrayWidgetView(trayManager: fixture.tray, isDetail: isDetail,
                onInteractionChanged: isDetail ? nil : { _ in })
            try render(tray, size: CGSize(width: 200, height: 156), scheme: .dark, defaults: fixture.defaults,
                path: output.appendingPathComponent(isDetail ? "inactive.png" : "overview.png"),
                controls: ["trayHeaderTitle"], absentControls: ["trayKeepOpen"])
        }
    }

    func testInboxAndGridEntryRenderInBothLanguagesAndAppearances() async throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("需要隔离待办收件箱界面渲染")
        }
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("XNookInboxPreview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "XNook.InboxPreview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        SettingsDefaults.register(on: defaults)
        let originalArguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer {
            UserDefaults.standard.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let pending = PendingTaskManager(storageURL: directory.appendingPathComponent("pending.json"))
        let focus = FocusSessionManager(userDefaults: defaults)
        let inbox = PendingTaskCoordinator(pending: pending, focus: focus)
        await inbox.prepare()
        for index in 0..<8 {
            let title = index == 0 ? String(repeating: "完整的待办标题 Long task title ", count: 5) : "待办 Task \(index + 1)"
            let added = await inbox.add(title: title)
            XCTAssertTrue(added)
        }
        let notes = NotesManager(storageURL: directory.appendingPathComponent("notes.json"))
        let tray = TrayManager(storageURL: directory.appendingPathComponent("tray.json"),
            resolveBookmark: { _ in nil }, makeBookmark: { _ in Data() })
        let resources = FocusResourceCoordinator(manager: focus, notes: notes, tray: tray)
        let output = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/feature-reintegration-20261024/ui/inbox")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for language in ["zh", "en"] {
            var arguments = originalArguments
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for scheme in [ColorScheme.dark, .light] {
                let suffix = "\(language)-\(scheme == .dark ? "dark" : "light")"
                try render(TaskInboxView(coordinator: inbox, onClose: {}), size: NSSize(width: 400, height: 420),
                    scheme: scheme, defaults: defaults, path: output.appendingPathComponent("inbox-\(suffix).png"))
                let removed = try XCTUnwrap(inbox.visibleTasks.first)
                await inbox.remove(id: removed.id)
                try render(TaskInboxView(coordinator: inbox, onClose: {}), size: NSSize(width: 400, height: 420),
                    scheme: scheme, defaults: defaults, path: output.appendingPathComponent("undo-\(suffix).png"),
                    controls: ["inboxUndoRemoval"])
                await inbox.undoRemoval()
                XCTAssertEqual(inbox.visibleTasks.first, removed)
                for section in [FocusSessionView.Section.currentTask, .recentTasks] {
                    let view = FocusSessionView(manager: focus, historyDisplayLimit: 3, trayFileCount: 0,
                        onCreateLinkedNote: { false }, onLinkTrayFiles: {}, onEndSession: {},
                        section: section, availableHeight: 116, resources: resources, pendingTasks: inbox)
                    try render(view, size: NSSize(width: 260, height: 136), scheme: scheme, defaults: defaults,
                        path: output.appendingPathComponent("grid-\(section == .currentTask ? "current" : "recent")-\(suffix).png"))
                }
            }
        }
        let first = try XCTUnwrap(pending.items.first)
        try await pending.markHandoff(id: first.id)
        defaults.set(Data("invalid history".utf8), forKey: "nookflow.sessions")
        await inbox.retryStorage()
        XCTAssertTrue(inbox.hasStorageIssue)
        XCTAssertEqual(inbox.visibleTasks.count, 8)
        try render(TaskInboxView(coordinator: inbox, onClose: {}), size: NSSize(width: 400, height: 420),
            scheme: .light, defaults: defaults, path: output.appendingPathComponent("inbox-blocked.png"))
        XCTAssertEqual(defaults.double(forKey: "panelBaseHeight"), 200)
    }

    private func render<Content: View>(_ content: Content, size: NSSize, scheme: ColorScheme,
                                      defaults: UserDefaults, path: URL, controls: [String] = [], absentControls: [String] = []) throws {
        var frames: [String: CGRect] = [:]
        let host = NSHostingView(rootView: content.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, scheme).defaultAppStorage(defaults)
            .coordinateSpace(name: "expandedPanelDebugGeometry")
            .environment(\.reportsExpandedPanelDebugGeometry, true)
            .onPreferenceChange(ExpandedPanelDebugGeometryKey.self) { frames = $0 })
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(host.bounds.size, size)
        for key in absentControls { XCTAssertNil(frames[key], key) }
        for (index, key) in controls.enumerated() {
            let frame = try XCTUnwrap(frames[key], key)
            XCTAssertFalse(frame.isEmpty, key)
            XCTAssertTrue(host.bounds.insetBy(dx: -1, dy: -1).contains(frame), "\(path.lastPathComponent) \(key) \(frame)")
            for other in controls.dropFirst(index + 1) {
                XCTAssertFalse(frame.intersects(try XCTUnwrap(frames[other])), "\(key) / \(other)")
            }
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, 1000)
        try png.write(to: path, options: .atomic)
    }
}

/// 在离屏宿主内触发生产按钮的动作，不发送系统鼠标事件。
private struct TrayPinTestStyle: PrimitiveButtonStyle {
    let capture: (@escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.onAppear { capture(configuration.trigger) }
    }
}
