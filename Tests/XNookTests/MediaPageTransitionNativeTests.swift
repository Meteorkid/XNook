import AppKit
import Combine
import Observation
import SwiftUI
import XCTest
@testable import XNook

/// 通过正常的导航请求验证真实面板，不展示窗口或连接系统媒体源。
@MainActor
final class MediaPageTransitionNativeTests: XCTestCase {
    func testMediaRoundTripKeepsSourceUntilLandingAndRestoresOverview() async throws {
        try requireNativeRendering()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            throw XCTSkip("系统已启用减少动态效果，改由无动画用例验证")
        }
        for mediaWidth in [CGFloat(460), 240] {
            try await assertRoundTrip(mediaWidth: mediaWidth)
        }
    }

    private func assertRoundTrip(mediaWidth: CGFloat) async throws {
        let preview = try MediaPageTransitionPreview(reduceMotion: false, mediaWidth: mediaWidth)
        defer { preview.close() }

        // 几何截图只在中点停留，避免繁忙的离屏宿主在两次布局之间越过采样区间。
        // 目标页测量、封面生成和超时仍走真实流程，另用系统时钟独立检查连续播放。
        let elapsed = preview.store.elapsedTime
        var holdMidpoint = true
        preview.store.elapsedTime = { start in
            holdMidpoint ? min(elapsed(start), IslandMotion.mediaHeroDuration / 2) : elapsed(start)
        }
        try await preview.waitFor("概览封面完成布局") {
            preview.frames["mediaWidgetArtwork"] != nil
        }
        let originalArtwork = try XCTUnwrap(preview.frames["mediaWidgetArtwork"])
        let originalBody = try XCTUnwrap(preview.frames["expandedPanelBody"])
        let originalCalendar = try XCTUnwrap(preview.frames["expandedPanelWidget-calendar"])
        try preview.assertNeutralHeader()
        try preview.saveFrame(named: "overview-start")

        preview.store.selectionRequests.send(.media)
        try await preview.waitFor("正向媒体转场") { preview.store.transition?.toDetail == true }
        let forward = try XCTUnwrap(preview.store.transition)
        XCTAssertNil(preview.model.selected, "详情页提前提交会让原网格首帧消失")

        preview.store.selectionRequests.send(.media)
        XCTAssertEqual(preview.store.transition?.id, forward.id, "重复点击不应重新起跳")
        let movingForward = try await preview.captureMovingFrame(named: "forward")
        holdMidpoint = false
        XCTAssertGreaterThan(movingForward.displayedSize.width, mediaWidth)
        XCTAssertLessThan(movingForward.displayedSize.width, MediaPageTransitionPreview.overviewWidth)
        XCTAssertNil(preview.model.selected)
        let forwardArtwork = try XCTUnwrap(movingForward.artwork)
        assertSameRect(forwardArtwork.frame(progress: 0, panelWidth: originalBody.width)
            .offsetBy(dx: originalBody.minX, dy: originalBody.minY), originalArtwork)

        try await preview.waitFor("详情完成落位") {
            preview.model.selected == .media && preview.store.transition == nil
                && preview.frames["mediaWidgetProgress"] != nil
        }
        let detailArtwork = try XCTUnwrap(preview.frames["mediaWidgetArtwork"])
        let detailBody = try XCTUnwrap(preview.frames["expandedPanelBody"])
        XCTAssertNotEqual(detailArtwork.origin, originalArtwork.origin)
        XCTAssertEqual(detailArtwork.width, originalArtwork.width, accuracy: 1)
        XCTAssertNil(preview.frames["expandedPanelWidget-calendar"])
        assertSameRect(forwardArtwork.frame(progress: 1, panelWidth: detailBody.width)
            .offsetBy(dx: detailBody.minX, dy: detailBody.minY), detailArtwork)
        try preview.assertNeutralHeader()
        try preview.saveFrame(named: "detail-landed")

        holdMidpoint = true
        preview.store.selectionRequests.send(nil)
        try await preview.waitFor("反向媒体转场") { preview.store.transition?.toDetail == false }
        XCTAssertEqual(preview.model.selected, .media, "反向落位前详情仍应保持为当前页")
        let movingBackward = try await preview.captureMovingFrame(named: "reverse")
        holdMidpoint = false
        let reverseArtwork = try XCTUnwrap(movingBackward.artwork)
        assertSameRect(reverseArtwork.frame(progress: 0, panelWidth: detailBody.width)
            .offsetBy(dx: detailBody.minX, dy: detailBody.minY), detailArtwork)
        try await preview.waitFor("概览完成落位") {
            preview.model.selected == nil && preview.store.transition == nil
                && preview.frames["expandedPanelWidget-calendar"] != nil
                && preview.frames["mediaWidgetProgress"] == nil
        }
        assertSameRect(try XCTUnwrap(preview.frames["mediaWidgetArtwork"]), originalArtwork)
        assertSameRect(try XCTUnwrap(preview.frames["expandedPanelWidget-calendar"]), originalCalendar)
        let returnedBody = try XCTUnwrap(preview.frames["expandedPanelBody"])
        assertSameRect(reverseArtwork.frame(progress: 1, panelWidth: returnedBody.width)
            .offsetBy(dx: returnedBody.minX, dy: returnedBody.minY), originalArtwork)
        try preview.assertNeutralHeader()
        try preview.saveFrame(named: "overview-returned")
        XCTAssertFalse(preview.window.isVisible)
    }

    func testArtworkTransitionRunsBothDirectionsOnSystemClock() async throws {
        try requireNativeRendering()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            throw XCTSkip("系统已启用减少动态效果，改由无动画用例验证")
        }
        for width in [CGFloat(460), 240] {
            let preview = try MediaPageTransitionPreview(reduceMotion: false, mediaWidth: width)
            defer { preview.close() }
            try await preview.waitFor("概览封面完成布局") { preview.frames["mediaWidgetArtwork"] != nil }
            for toDetail in [true, false] {
                var animated = false
                let observation = preview.store.$transition.sink { transition in
                    if let transition, transition.toDetail == toDetail, transition.artwork != nil,
                       transition.progress > 0, transition.progress < 1 { animated = true }
                }
                defer { observation.cancel() }
                preview.store.selectionRequests.send(toDetail ? .media : nil)
                try await preview.waitFor("系统时钟下媒体转场落位") {
                    (preview.model.selected == .media) == toDetail && preview.store.transition == nil
                        && (preview.frames["mediaWidgetProgress"] != nil) == toDetail
                }
                XCTAssertTrue(animated, "必须经过封面转场而非跳转到终点，宽度 \(width)，进入详情 \(toDetail)")
            }
        }
    }

    func testReduceMotionNavigatesWithoutStagingMedia() async throws {
        try requireNativeRendering()
        let preview = try MediaPageTransitionPreview(reduceMotion: true)
        defer { preview.close() }

        try await preview.waitFor("减少动态模式下概览加载") {
            preview.frames["mediaWidgetArtwork"] != nil
        }
        preview.store.selectionRequests.send(.media)
        try await preview.waitFor("减少动态模式下详情加载") {
            preview.model.selected == .media && preview.frames["mediaWidgetProgress"] != nil
        }
        XCTAssertNil(preview.store.transition)
        preview.store.selectionRequests.send(nil)
        try await preview.waitFor("减少动态模式下返回概览") {
            preview.model.selected == nil && preview.frames["mediaWidgetProgress"] == nil
        }
        XCTAssertNil(preview.store.transition)
        XCTAssertFalse(preview.window.isVisible)
    }

    func testMediaDetailKeepsReturnButtonInCompactNotchHeader() async throws {
        try requireNativeRendering()
        try await inBothLanguages { _ in try await assertCompactNotchHeader() }
    }

    private func assertCompactNotchHeader() async throws {
        let deadZone = NotchDeadZone(width: 200, height: 32)
        // 460pt 面板的刘海左侧只剩 122pt，四个图标标签也放不下。
        let preview = try MediaPageTransitionPreview(reduceMotion: true, mediaWidth: 460, deadZone: deadZone)
        defer { preview.close() }

        try await preview.waitFor("概览完成布局") { preview.frames["mediaWidgetHeader"] != nil }
        preview.store.selectionRequests.send(.media)
        try await preview.waitFor("窄媒体详情完成布局") {
            preview.model.selected == .media && preview.frames["mediaWidgetProgress"] != nil
                && preview.frames["mediaWidgetHeader"] == nil
        }

        let header = try XCTUnwrap(preview.frames["expandedPanelHeader"])
        XCTAssertEqual(header.width, 460, accuracy: 1)
        let notch = CGRect(x: header.midX - deadZone.width / 2, y: header.minY,
                           width: deadZone.width, height: deadZone.height)
        let back = try XCTUnwrap(preview.frames["expandedPanelOverview"], "紧凑导航须保留独立返回入口")
        let mediaTitle = try XCTUnwrap(preview.frames["expandedPanelNamedNavigation-media"],
            "紧凑导航须保留带媒体页名称的菜单")
        let settings = try XCTUnwrap(preview.frames["expandedPanelSettings"])
        let close = try XCTUnwrap(preview.frames["expandedPanelClose"])
        XCTAssertLessThan(back.midX, header.midX)
        XCTAssertLessThanOrEqual(back.maxX, mediaTitle.minX)
        XCTAssertGreaterThanOrEqual(back.height, 28)
        for button in [back, mediaTitle, settings, close] {
            XCTAssertTrue(header.insetBy(dx: -1, dy: -1).contains(button))
            XCTAssertFalse(button.intersects(notch))
        }
    }

    func testOverviewTitleSurvivesBothDirectionsThroughNotchWidth() async throws {
        try requireNativeRendering()
        try await inBothLanguages { _ in try await assertStableNavigationDuringResize() }
    }

    private func inBothLanguages(_ check: (String) async throws -> Void) async throws {
        let originalLanguage = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(originalLanguage, forName: UserDefaults.argumentDomain) }
        for language in ["zh", "en"] {
            var arguments = originalLanguage
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            try await check(language)
        }
    }

    private func assertStableNavigationDuringResize() async throws {
        let preview = try MediaPageTransitionPreview(reduceMotion: true,
            deadZone: NotchDeadZone(width: 224, height: 32))
        defer { preview.close() }

        try await preview.waitFor("概览完成布局") { preview.frames["mediaWidgetHeader"] != nil }
        let originalTitle = try XCTUnwrap(preview.frames["expandedPanelOverviewTitle"])
        let originalHeader = try XCTUnwrap(preview.frames["expandedPanelHeader"])
        let originalTitleOffset = originalTitle.minX - originalHeader.minX

        let widths: [CGFloat] = [800, 640, 520, 472, 460]
        for toDetail in [true, false] {
            // 重放外壳宽度，像真实转场一样先保留源页，避免主线程繁忙时跳过中间帧。
            preview.model.selected = toDetail ? nil : .media
            try await preview.waitFor("源页完成布局") {
                (preview.frames["mediaWidgetProgress"] != nil) == !toDetail
            }
            var previousTabs: Set<String>?
            for width in toDetail ? widths : Array(widths.reversed()) {
                preview.model.displayWidth = width
                try await preview.waitFor("顶栏宽度更新到 \(width)") {
                    abs((preview.frames["expandedPanelHeader"]?.width ?? 0) - width) < 1
                }
                let currentTitle = try XCTUnwrap(preview.frames["expandedPanelOverviewTitle"], "过渡中须保留概览文字")
                let header = try XCTUnwrap(preview.frames["expandedPanelHeader"])
                XCTAssertEqual(currentTitle.minX - header.minX, originalTitleOffset, accuracy: 1,
                    "切换箭头和网格图标时不得挤动概览文字")
                let tabs = Set(preview.frames.keys.filter { $0.hasPrefix("expandedPanelNavTitle-") })
                if let previousTabs {
                    XCTAssertTrue(toDetail ? tabs.isSubset(of: previousTabs) : previousTabs.isSubset(of: tabs),
                        "次要标题随空间单向折叠或恢复")
                }
                previousTabs = tabs
            }
        }
    }

    func testCompactMediaHeaderKeepsNavigationMenuWhenItFits() async throws {
        try requireNativeRendering()
        try await inBothLanguages { language in
            try await assertCompactMediaHeaderMenuAndTitle(width: language == "zh" ? 220 : 260)
        }
    }

    private func assertCompactMediaHeaderMenuAndTitle(width: CGFloat) async throws {
        let preview = try MediaPageTransitionPreview(reduceMotion: true, mediaWidth: width)
        defer { preview.close() }

        preview.model.selected = .media
        try await preview.waitFor("紧凑媒体导航完成布局") { preview.frames["mediaWidgetProgress"] != nil }
        let title = try XCTUnwrap(preview.frames["expandedPanelOverviewTitle"])
        let menu = try XCTUnwrap(preview.frames["expandedPanelNamedNavigation-media"], "折叠菜单须显示当前页名称")
        let settings = try XCTUnwrap(preview.frames["expandedPanelSettings"])
        XCTAssertLessThan(title.maxX, menu.minX)
        XCTAssertLessThan(menu.maxX, settings.minX)
    }

    func testMediaWithoutArtworkStillCompletesNavigation() async throws {
        try requireNativeRendering()
        let preview = try MediaPageTransitionPreview(reduceMotion: false, mediaHasContent: false)
        defer { preview.close() }

        try await preview.waitFor("无曲目概览加载") {
            preview.frames["mediaWidgetEmptyState"] != nil && preview.frames["mediaWidgetHeader"] != nil
        }
        XCTAssertNil(preview.frames["mediaWidgetArtwork"])
        preview.store.selectionRequests.send(.media)
        try await preview.waitFor("无封面时正常进入媒体详情") {
            preview.model.selected == .media && preview.store.transition == nil
                && preview.frames["mediaWidgetEmptyState"] != nil && preview.frames["mediaWidgetHeader"] == nil
        }
        preview.store.selectionRequests.send(nil)
        try await preview.waitFor("无封面时正常返回概览") {
            preview.model.selected == nil && preview.store.transition == nil
                && preview.frames["mediaWidgetHeader"] != nil
        }
        XCTAssertFalse(preview.window.isVisible)
    }

    private func requireNativeRendering() throws {
        #if !DEBUG
        throw XCTSkip("面板几何探针只在 Debug 构建可用")
        #endif
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 执行媒体转场离屏验收")
        }
        _ = NSApplication.shared
    }

    private func assertSameRect(_ actual: CGRect, _ original: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, original.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.minY, original.minY, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.width, original.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.height, original.height, accuracy: 1, file: file, line: line)
    }
}

@Observable @MainActor
private final class MediaPageTransitionPreviewModel {
    var selected: NotchContentView.WidgetType?
    var displayWidth: CGFloat?
}

@MainActor
private final class MediaPageTransitionPreview {
    static let overviewWidth: CGFloat = 800
    static let height: CGFloat = 420
    let mediaWidth: CGFloat
    let fixture: WorkflowPreviewFixture
    let store = PanelCardMorphStore()
    let model = MediaPageTransitionPreviewModel()
    let window: NSWindow
    let host: NSHostingView<MediaPageTransitionPreviewSurface>
    var frames: [String: CGRect] { record.frames }
    private let record = MediaPageTransitionPreviewRecord()

    init(reduceMotion: Bool, mediaHasContent: Bool = true, mediaWidth: CGFloat = 460,
         deadZone: NotchDeadZone = .none) throws {
        self.mediaWidth = mediaWidth
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0,
            mediaHasContent: mediaHasContent, calendarEventTitles: [])
        self.fixture = fixture
        fixture.defaults.set(reduceMotion, forKey: "reduceMotion")
        fixture.defaults.set(IslandBackgroundStyle.solid.rawValue, forKey: "islandBackgroundStyle")
        fixture.defaults.set(false, forKey: "showTaskInboxShortcut")
        fixture.defaults.set(false, forKey: "showLyrics")
        fixture.media.duration = 180
        fixture.media.elapsedTime = 45
        let size = CGSize(width: Self.overviewWidth, height: Self.height)
        let host = NSHostingView(rootView: MediaPageTransitionPreviewSurface(fixture: fixture,
            store: store, model: model, record: record, mediaWidth: mediaWidth, deadZone: deadZone))
        self.host = host
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -10000, y: -10000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
    }

    func close() {
        window.contentView = nil
        window.close()
        fixture.cleanUp()
    }

    func waitFor(_ outcome: String, condition: () -> Bool) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        repeat {
            host.layoutSubtreeIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 4_000_000)
        } while ProcessInfo.processInfo.systemUptime < deadline
        _ = try XCTUnwrap(condition() ? true : nil,
            "\(outcome)；selected=\(String(describing: model.selected)) transitionProgress=\(String(describing: store.transition?.progress)) frames=\(frames.keys.sorted())")
    }

    func captureMovingFrame(named name: String) async throws -> MediaPageTransition {
        try await waitFor("\(name) 封面和面板移动到中段") {
            guard let transition = store.transition else { return false }
            return transition.artwork != nil && abs(transition.progress - 0.5) < 0.001
                && abs((frames["expandedPanelHeader"]?.width ?? 0) - transition.displayedSize.width) < 1
                && frames["mediaTransitionArtwork"] != nil
        }
        let moving = try XCTUnwrap(store.transition)
        let hero = try XCTUnwrap(frames["mediaTransitionArtwork"])
        let header = try XCTUnwrap(frames["expandedPanelHeader"])
        let aperture = CGRect(x: header.midX - moving.displayedSize.width / 2,
            y: header.maxY, width: moving.displayedSize.width, height: moving.displayedSize.height - header.height)
        XCTAssertEqual(hero.width, 100, accuracy: 1, "要测到实际封面，而不是覆盖整个窗体的容器")
        // 几何 preference 可能比进度发布晚一个刷新周期；裁剪边界允许一帧位移。
        XCTAssertTrue(aperture.insetBy(dx: -16, dy: -2).contains(hero), "封面不可滑出面板：\(hero)，\(aperture)")
        XCTAssertNotNil(frames["expandedPanelWidget-calendar"], "正反向的概览网格必须参与同一段过渡")
        XCTAssertNotNil(frames["mediaWidgetProgress"], "详情应已布局，交接时不能再初次测量")
        try saveFrame(named: name)
        return moving
    }

    func saveFrame(named name: String) throws {
        let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/media-transition-repair-20261203/native-frames")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent("\(Int(mediaWidth))-\(name).png"), options: .atomic)
    }

    func assertNeutralHeader(file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = try XCTUnwrap(frames["expandedPanelHeader"], file: file, line: line)
        for id in ["expandedPanelSettings", "expandedPanelClose"] {
            let button = try XCTUnwrap(frames[id], file: file, line: line)
            XCTAssertTrue(frame.insetBy(dx: -1, dy: -1).contains(button),
                          "窄面板的操作按钮也必须留在顶栏内", file: file, line: line)
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds), file: file, line: line)
        host.cacheDisplay(in: host.bounds, to: bitmap)
        // 中部空白背景同时避开顶部工具按钮和底部分隔线。
        let x = Int(Double(bitmap.pixelsWide) * 0.57)
        let y = Int((frame.minY + frame.height * 0.22) * CGFloat(bitmap.pixelsHigh) / host.bounds.height)
        let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), file: file, line: line)
        XCTAssertLessThan(abs(color.redComponent - color.greenComponent), 0.10,
                          "顶栏不能残留测试用红底", file: file, line: line)
        XCTAssertLessThan(color.redComponent, 0.30, "深色顶栏应保持暗色背景", file: file, line: line)
    }
}

@MainActor
private final class MediaPageTransitionPreviewRecord {
    var frames: [String: CGRect] = [:]
}

@MainActor
private struct MediaPageTransitionPreviewSurface: View {
    let fixture: WorkflowPreviewFixture
    @ObservedObject var store: PanelCardMorphStore
    @Bindable var model: MediaPageTransitionPreviewModel
    let record: MediaPageTransitionPreviewRecord
    let mediaWidth: CGFloat
    let deadZone: NotchDeadZone

    var body: some View {
        let overviewWidth = MediaPageTransitionPreview.overviewWidth
        let height = MediaPageTransitionPreview.height
        let width = model.selected == .media ? mediaWidth : overviewWidth
        let visualWidth = model.displayWidth ?? store.transition?.displayedSize.width ?? width

        ExpandedPanelView(selectedWidget: $model.selected, cardMorph: store, calendarRecenterTrigger: .constant(0),
            enabledWidgets: [.media, .calendar, .tray], panelWidth: width, panelDisplayWidth: visualWidth,
            mediaManager: fixture.media, calendarManager: fixture.calendar, notesManager: fixture.notes,
            trayManager: fixture.tray, focusSessionManager: fixture.focus, showHistory: false, historyDisplayLimit: 3,
            onCreateLinkedNote: { false }, onLinkTrayFiles: {}, onEndSession: {}, onOpenNote: { _ in false },
            onOpenFile: { _ in false }, onStartFocus: { _ in }, onInteractionChanged: { _ in },
            onLinksPresentationChanged: { _ in }, onSettings: {}, onClose: {}, onMeasurement: { _ in },
            deadZone: deadZone, overviewWidth: overviewWidth, mediaWidth: mediaWidth, visiblePanelHeight: height)
            .frame(width: visualWidth, height: height, alignment: .top)
            .background(IslandStyle.surface(for: .dark))
            .frame(width: overviewWidth, height: height, alignment: .top)
            .environment(\.colorScheme, .dark)
            .environment(\.reportsExpandedPanelDebugGeometry, true)
            .defaultAppStorage(fixture.defaults)
            .onPreferenceChange(ExpandedPanelDebugGeometryKey.self) { record.frames = $0 }
    }
}
