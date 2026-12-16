import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class PanelPluginNativeTests: XCTestCase {
    func testGalleryEditorsAndManagementInBothLanguagesAndAppearances() throws {
        try requireRendering()
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        for lang in ["zh", "en"] {
            var arguments = original
            arguments["appLanguage"] = lang
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            for scheme in [ColorScheme.dark, .light] {
                let suite = "XNookTests.PluginUI.\(UUID().uuidString)"
                let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
                defer { defaults.removePersistentDomain(forName: suite) }
                let store = PanelPluginStore(defaults: defaults)
                let session = PanelPluginSession()
                let center = PanelPluginCenter(store: store, header: {
                    HStack {
                        Label(L10n.pluginMarket, systemImage: "puzzlepiece.extension").font(.headline)
                        Spacer()
                        Image(systemName: "xmark")
                    }.padding(.horizontal, 16).frame(height: 48)
                }, session: session)
                let suffix = "\(lang)-\(scheme == .dark ? "dark" : "light")"
                try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                    try self.assertCards(record)
                    try self.capture(host, "available-" + suffix)
                    session.onlyInstalled = true
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginEmpty"])
                    session.onlyInstalled = false
                    session.edit(.dualClock, library: store.library)
                    self.settle(host)
                    try self.assertEditor(record, form: "pluginClockForm")
                    try self.capture(host, "clock-" + suffix)
                    session.save(to: store)
                    session.edit(.countdown, library: store.library)
                    session.draft?.title = lang == "zh" ? "发布 Mac 版" : "Mac release"
                    session.draft?.deadline = PanelPluginConfiguration.minute(Date().addingTimeInterval(3 * 86400 + 4 * 3600 + 22 * 60))
                    self.settle(host)
                    try self.assertEditor(record, form: "pluginCountdownForm")
                    try self.capture(host, "countdown-" + suffix)
                    session.save(to: store)
                    XCTAssertNil(session.errorMessage)
                    try store.perform(.overview(.countdown, true), expecting: store.library)
                    try store.perform(.pin(.dualClock, true), expecting: store.library)
                    self.settle(host)
                    try self.assertCards(record)
                    try self.capture(host, "managed-" + suffix)
                    try store.perform(.enable(.dualClock, false), expecting: store.library)
                    self.settle(host)
                    try self.assertCards(record)
                    XCTAssertNil(store.library.pinned)
                }
                let profiles = PanelLayoutProfileStore(defaults: defaults)
                let nav = PanelLayoutLibrarySession(currentLayout: .factoryDefault, store: profiles)
                nav.section = .plugins
                let hub = PanelLayoutLibraryView(store: profiles, currentLayout: .factoryDefault, session: nav, plugins: store,
                                                 onApply: { _ in XCTFail() }, onClose: { XCTFail() })
                try render(hub, scheme: scheme, width: 520, height: 440) { host, record in
                    try self.assertCards(record)
                    try self.capture(host, "integrated-" + suffix)
                    nav.section = .gallery
                    self.settle(host)
                    XCTAssertNotNil(record.frames["layoutGalleryItem-专注写作"])
                    XCTAssertNil(record.frames["pluginCenter"])
                    nav.section = .library
                    self.settle(host)
                    XCTAssertNotNil(record.frames["panelLayoutLibraryFooter"])
                    try self.capture(host, "library-" + suffix)
                }
                XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
                XCTAssertNil(defaults.object(forKey: PanelLayoutProfileStore.storageKey))
            }
        }
    }

    func testBothCardsAndPinnedLinesFitNarrowWidths() throws {
        try requireRendering()
        let entries: [InstalledPanelPlugin] = [
            .init(configuration: .dualClock(first: "America/Argentina/Buenos_Aires", second: "Pacific/Kiritimati")),
            .init(configuration: .countdown(title: String(repeating: "长", count: 40),
                                             deadline: Date().addingTimeInterval(86_400 * 103 + 7500)))
        ]
        for width: CGFloat in [144, 304, 520, 540, 784] {
            let height = PanelPluginStrip.height(count: entries.count, width: width)
            let strip = PanelPluginStrip(items: entries, width: width, active: false, open: {})
            try render(strip, scheme: .dark, width: width, height: height) { host, record in
                let clock = try XCTUnwrap(record.frames["pluginOverview-dualClock"])
                let countdown = try XCTUnwrap(record.frames["pluginOverview-countdown"])
                XCTAssertFalse(clock.intersects(countdown))
                XCTAssertEqual(max(clock.maxY, countdown.maxY), height, accuracy: 0.6)
                XCTAssertEqual(max(clock.maxX, countdown.maxX), width, accuracy: 0.6)
                for entry in entries {
                    let card = try XCTUnwrap(record.frames["pluginOverview-" + entry.id.rawValue])
                    let face = try XCTUnwrap(record.frames["pluginFace-" + entry.id.rawValue])
                    XCTAssertTrue(card.insetBy(dx: -0.6, dy: -0.6).contains(face))
                }
                try self.capture(host, "strip-\(Int(width))")
            }
        }
        for entry in entries {
            let line = PinnedPluginLine(configuration: entry.configuration, active: false)
            try render(line, scheme: .dark, width: 112, height: 18) { host, record in
                let frame = try XCTUnwrap(record.frames["pluginPinned-" + entry.id.rawValue])
                XCTAssertLessThanOrEqual(frame.width, 112.5)
                XCTAssertLessThanOrEqual(frame.height, 18.5)
                try self.capture(host, "pinned-" + entry.id.rawValue)
            }
        }
    }

    private func requireRendering() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证插件界面")
        }
        _ = NSApplication.shared
    }

    private func assertCards(_ record: PluginGeometry) throws {
        let viewport = try XCTUnwrap(record.frames["pluginList"])
        for id in PanelPluginID.allCases {
            let card = try XCTUnwrap(record.frames["pluginCard-" + id.rawValue])
            XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(card), "\(id): \(card), \(viewport)")
            let content = try XCTUnwrap(record.frames["pluginFace-" + id.rawValue])
            XCTAssertTrue(card.insetBy(dx: -1, dy: -1).contains(content))
        }
    }

    private func assertEditor(_ record: PluginGeometry, form: String) throws {
        let surface = try XCTUnwrap(record.frames["pluginCenter"])
        let fields = try XCTUnwrap(record.frames[form])
        let footer = try XCTUnwrap(record.frames["pluginEditorFooter"])
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(fields))
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(footer))
        XCTAssertLessThanOrEqual(fields.maxY, footer.minY)
    }

    private func render<Content: View>(_ view: Content, scheme: ColorScheme, width: CGFloat, height: CGFloat,
                                      verify: (NSView, PluginGeometry) throws -> Void) throws {
        let record = PluginGeometry()
        let host = NSHostingView(rootView: view.frame(width: width, height: height)
            .background(IslandStyle.surface(for: scheme))
            .environment(\.colorScheme, scheme)
            .environment(\.reportsExpandedPanelDebugGeometry, true)
            .coordinateSpace(name: "expandedPanelDebugGeometry")
            .onPreferenceChange(ExpandedPanelDebugGeometryKey.self) { record.frames = $0 })
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        settle(host)
        XCTAssertFalse(window.isVisible)
        try verify(host, record)
    }

    private func settle(_ host: NSView) {
        for _ in 0..<4 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
        }
    }

    private func capture(_ host: NSView, _ label: String) throws {
        guard let path = ProcessInfo.processInfo.environment["XNOOK_UI_EVIDENCE_DIR"] else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: folder.appendingPathComponent(label + ".png"), options: .atomic)
    }
}

@MainActor
private final class PluginGeometry {
    var frames: [String: CGRect] = [:]
}
