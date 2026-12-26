import AppKit
import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class PanelPluginNativeTests: XCTestCase {
    private let builtinIDs: [PanelPluginWorkID] = [.builtinWorldClock, .builtinCountdown]
    private let sampleIDs: [PanelPluginWorkID] = [
        PanelPluginWorkID(rawValue: "sample.london-tokyo-clocks")!,
        PanelPluginWorkID(rawValue: "sample.project-delivery-countdown")!
    ]

    func testMarketplaceDiscoverImportCreatorAndManagementInBothLanguagesAndAppearances() throws {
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
                let center = PanelPluginCenter(store: store, session: session, header: {
                    HStack {
                        Label(L10n.pluginMarket, systemImage: "puzzlepiece.extension").font(.headline)
                        Spacer()
                        Image(systemName: "xmark")
                    }.padding(.horizontal, 16).frame(height: 48)
                })
                let suffix = "\(lang)-\(scheme == .dark ? "dark" : "light")"
                try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                    // 首屏校验六款官方作品；首屏下方的示例通过搜索进入实际视口。
                    try self.capture(host, "discover-" + suffix)
                    try self.assertOfficialShelf(record)
                    session.query = "XNook Samples"
                    self.settle(host)
                    try self.assertRows(record, ids: self.sampleIDs)

                    // 搜索与分类筛选。
                    session.query = lang == "zh" ? "伦敦" : "London"
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginRow-sample.london-tokyo-clocks"])
                    XCTAssertNil(record.frames["pluginRow-xnook.world-clock"])
                    session.query = ""
                    session.category = .time
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginRow-xnook.world-clock"])
                    XCTAssertNotNil(record.frames["pluginRow-sample.london-tokyo-clocks"])
                    XCTAssertNil(record.frames["pluginRow-xnook.countdown"])
                    XCTAssertNil(record.frames["pluginRow-sample.project-delivery-countdown"])
                    session.category = nil
                    session.query = "no-such-work"
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginEmptyFiltered"])
                    session.query = ""
                    self.settle(host)

                    // 已添加为空。
                    session.onlyInstalled = true
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginEmpty"])
                    try self.capture(host, "added-empty-" + suffix)
                    session.onlyInstalled = false
                    self.settle(host)

                    // 详情页（未添加）。
                    session.openDetail(.builtinWorldClock, in: store.library)
                    self.settle(host)
                    try self.assertDetail(record, installed: false)
                    try self.capture(host, "detail-clock-" + suffix)
                    session.closeDetail()
                    self.settle(host)

                    // 内置作品编辑器。
                    session.edit(.dualClock, library: store.library)
                    self.settle(host)
                    try self.assertEditor(record, form: "pluginClockForm")
                    try self.capture(host, "clock-editor-" + suffix)
                    session.save(to: store)
                    XCTAssertNil(session.draft)
                    XCTAssertNil(session.errorMessage)
                    self.settle(host)

                    session.edit(.countdown, library: store.library)
                    session.draft?.title = lang == "zh" ? "发布 Mac 版" : "Mac release"
                    session.draft?.deadline = PanelPluginConfiguration.minute(
                        Date().addingTimeInterval(3 * 86400 + 4 * 3600 + 22 * 60))
                    self.settle(host)
                    try self.assertEditor(record, form: "pluginCountdownForm")
                    try self.capture(host, "countdown-editor-" + suffix)
                    session.save(to: store)
                    XCTAssertNil(session.errorMessage)
                    XCTAssertNil(session.draft)
                    self.settle(host)

                    try store.perform(.overview(.builtin(.countdown), true), expecting: store.library)
                    try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
                    self.settle(host)
                    try self.assertOfficialShelf(record)
                    XCTAssertEqual(session.visibleEntries(library: store.library).suffix(2).map(\.id), self.sampleIDs)

                    session.onlyInstalled = true
                    self.settle(host)
                    try self.assertRows(record, ids: self.builtinIDs)
                    try self.capture(host, "added-managed-" + suffix)
                    try store.perform(.enable(.builtin(.dualClock), false), expecting: store.library)
                    self.settle(host)
                    XCTAssertNil(store.library.pinned)
                    try self.assertRows(record, ids: self.builtinIDs)
                    try store.perform(.enable(.builtin(.dualClock), true), expecting: store.library)
                    try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
                    session.onlyInstalled = false
                    self.settle(host)

                    // 示例作品导入预览（尚未写入）→ 确认安装。
                    session.loadSamplesIfNeeded()
                    let sample = try XCTUnwrap(session.samples.first)
                    session.importManifest(sample, sourceName: "london-tokyo-clocks.xnook-plugin.json",
                                           origin: .sample, library: store.library)
                    self.settle(host)
                    XCTAssertNil(store.library.plugin(sample.id))
                    try self.assertImportPreview(record)
                    try self.capture(host, "import-preview-" + suffix)
                    session.confirmImport(in: store)
                    self.settle(host)
                    XCTAssertNotNil(store.library.plugin(sample.id))
                    XCTAssertNotNil(session.statusMessage)
                    try self.assertOfficialShelf(record)
                    session.query = "sample."
                    self.settle(host)
                    try self.assertRows(record, ids: self.sampleIDs)
                    session.query = ""

                    // 同版本同内容再次导入：提示已安装，不产生重复作品。
                    session.importManifest(sample, sourceName: "london-tokyo-clocks.xnook-plugin.json",
                                           origin: .sample, library: store.library)
                    self.settle(host)
                    XCTAssertEqual(session.pendingImport?.action, .alreadyInstalled(version: "1.0.0"))
                    try self.assertImportPreview(record)
                    session.cancelImport()
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginList"])

                    // 创作者：模板表单 → 实时预览 → 导出前确认。
                    session.startCreating()
                    self.settle(host)
                    let draft = try XCTUnwrap(session.creator)
                    XCTAssertNotNil(record.frames["pluginCreatorForm"])
                    XCTAssertNotNil(record.frames["pluginCreatorPreview"])
                    XCTAssertNotNil(record.frames["pluginCreatorFooter"])
                    try self.assertCreatorForm(record)
                    draft.idText = "alice.london-tokyo-shift"
                    draft.name = lang == "zh" ? "伦敦东京交接时间" : "London–Tokyo Shift"
                    draft.author = "Alice"
                    draft.summary = lang == "zh"
                        ? "在同一个卡片查看伦敦与东京的当地时间与跨日。"
                        : "See London and Tokyo local time and day offset in one card."
                    draft.versionText = "1.0.0"
                    self.settle(host)
                    XCTAssertTrue(draft.isValid)
                    try self.capture(host, "creator-" + suffix)
                    XCTAssertTrue(draft.prepareExportReview())
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginExportReviewFields"])
                    XCTAssertNotNil(record.frames["pluginCreatorFooter"])
                    try self.assertCreatorReview(record)
                    try self.capture(host, "creator-review-" + suffix)
                    draft.closeExportReview()
                    self.settle(host)
                    XCTAssertNotNil(record.frames["pluginCreatorForm"])
                    session.cancelCreating()
                    self.settle(host)
                    XCTAssertNil(session.creator)
                    XCTAssertNotNil(record.frames["pluginList"])
                }
                let profiles = PanelLayoutProfileStore(defaults: defaults)
                let nav = PanelLayoutLibrarySession(currentLayout: .factoryDefault, store: profiles)
                nav.section = .plugins
                let hub = PanelLayoutLibraryView(store: profiles, currentLayout: .factoryDefault, session: nav, plugins: store,
                                                 onApply: { _ in XCTFail() }, onClose: { XCTFail() })
                try render(hub, scheme: scheme, width: 520, height: 440) { host, record in
                    try self.assertOfficialShelf(record)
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

    func testUpdateRollbackDetailAndCountdownCreator() throws {
        try requireRendering()
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let now = PanelPluginConfiguration.minute(Date())
        for (lang, scheme) in [("zh", ColorScheme.dark), ("en", .light)] {
            var arguments = original
            arguments["appLanguage"] = lang
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let suite = "XNookTests.PluginUpdateUI.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = PanelPluginStore(defaults: defaults)
            let session = PanelPluginSession()
            let center = PanelPluginCenter(store: store, session: session, header: {
                HStack {
                    Label(L10n.pluginMarket, systemImage: "puzzlepiece.extension").font(.headline)
                    Spacer()
                }.padding(.horizontal, 16).frame(height: 48)
            })
            let id = PanelPluginWorkID(rawValue: "alice.delivery-tracker")!
            let v1 = makeManifest(id: id.rawValue, version: "1.0.0", kind: .countdown,
                                  name: lang == "zh" ? "交付倒计时" : "Delivery Countdown", author: "Alice",
                                  summary: lang == "zh" ? "第一版说明。" : "First version notes.",
                                  defaults: .countdown(title: "项目交付", days: 7), license: "MIT")
            let v2 = makeManifest(id: id.rawValue, version: "1.1.0", kind: .countdown,
                                  name: lang == "zh" ? "交付倒计时 Pro" : "Delivery Countdown Pro", author: "Alice",
                                  summary: lang == "zh" ? "第二版说明，增加时区能力。" : "Second version notes with time zones.",
                                  defaults: .countdown(title: "新默认项目", days: 14),
                                  capabilities: [.systemTime, .timeZones], license: "Apache-2.0")
            try store.perform(.install(v1, origin: .imported), expecting: store.library, now: now)
            try store.perform(.overview(id, true), expecting: store.library)
            try store.perform(.pin(id, true), expecting: store.library)
            let suffix = "\(lang)-\(scheme == .dark ? "dark" : "light")"
            try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                try self.assertOfficialShelf(record)
                session.query = id.rawValue
                self.settle(host)
                try self.assertRows(record, ids: [id])
                session.query = ""
                // 更新预览：明确提示版本变化、新增能力和配置保留。
                session.importData(try v2.encoded(), sourceName: "delivery-1.1.0.xnook-plugin.json",
                                   origin: .imported, library: store.library)
                self.settle(host)
                XCTAssertEqual(session.pendingImport?.action, .update(existingVersion: "1.0.0"))
                XCTAssertEqual(session.pendingImport?.addedCapabilities, [.timeZones])
                try self.assertImportPreview(record)
                try self.capture(host, "update-preview-" + suffix)

                session.confirmImport(in: store, now: now)
                self.settle(host)
                let updated = try XCTUnwrap(store.library.plugin(id))
                XCTAssertEqual(updated.manifest, v2)
                XCTAssertEqual(updated.configuration,
                               .countdown(title: "项目交付", deadline: now.addingTimeInterval(7 * 86_400)))
                XCTAssertTrue(updated.inOverview)
                XCTAssertEqual(store.library.pinnedID, id)
                XCTAssertEqual(updated.rollbackManifest, v1)
                XCTAssertNotNil(session.statusMessage)

                // 详情页：已安装状态 + 可回退。
                session.openDetail(id, in: store.library)
                self.settle(host)
                try self.assertDetail(record, installed: true)
                try self.capture(host, "detail-installed-" + suffix)

                session.request(.rollback(id), in: store, expecting: store.library)
                let confirmation = try XCTUnwrap(session.confirmation)
                XCTAssertTrue(confirmation.title.contains("1.0.0"))
                session.confirm(confirmation, in: store)
                self.settle(host)
                let rolledBack = try XCTUnwrap(store.library.plugin(id))
                XCTAssertEqual(rolledBack.manifest, v1)
                XCTAssertNil(rolledBack.rollbackManifest)
                XCTAssertEqual(rolledBack.configuration,
                               .countdown(title: "项目交付", deadline: now.addingTimeInterval(7 * 86_400)))
                XCTAssertTrue(rolledBack.inOverview)
                XCTAssertEqual(store.library.pinnedID, id)
                try self.assertDetail(record, installed: true)
                try self.capture(host, "detail-rolled-back-" + suffix)

                session.closeDetail()
                session.onlyInstalled = true
                self.settle(host)
                try self.assertRows(record, ids: [id])
                try self.capture(host, "added-imported-" + suffix)
                session.onlyInstalled = false

                // 创作者：倒计时模板 + 导出前确认。
                session.startCreating()
                self.settle(host)
                let draft = try XCTUnwrap(session.creator)
                draft.select(.countdown)
                draft.idText = "alice.quarter-sprint"
                draft.name = lang == "zh" ? "季度冲刺倒计时" : "Quarter Sprint Countdown"
                draft.author = "Alice"
                draft.summary = lang == "zh" ? "预设季度冲刺名称与天数，安装后按安装时间换算截止时间。"
                    : "Preset a sprint name and day count; the deadline is calculated at install time."
                draft.countdownTitle = lang == "zh" ? "季度冲刺" : "Quarter Sprint"
                draft.countdownDays = 5
                self.settle(host)
                XCTAssertTrue(draft.isValid)
                XCTAssertNotNil(record.frames["pluginCreatorForm"])
                try self.assertCreatorForm(record)
                XCTAssertTrue(draft.prepareExportReview())
                self.settle(host)
                try self.assertCreatorReview(record)
                try self.capture(host, "creator-countdown-review-" + suffix)
                draft.closeExportReview()
                session.cancelCreating()
            }
        }
    }

    func testCommunitySubscriptionAndUpdateFitInNativeMarketplace() async throws {
        try requireRendering()
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        for (lang, scheme) in [("zh", ColorScheme.dark), ("en", .light)] {
            let f = try CommunityFixture()
            defer { f.finish() }
            let session = f.session
            session.tab = .community
            var arguments = original
            arguments["appLanguage"] = lang
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let center = PanelPluginCenter(store: f.store, session: session) {
                HStack {
                    Label(L10n.pluginMarket, systemImage: "puzzlepiece.extension").font(.headline)
                    Spacer()
                    Image(systemName: "xmark")
                }.padding(.horizontal, 16).frame(height: 48)
            }
            try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                try self.assertRows(record, ids: self.sampleIDs)
                try self.capture(host, "community-samples-" + lang)
                session.showingSubscription = true
                self.settle(host)
                let form = try XCTUnwrap(record.frames["pluginSourceForm"])
                let surface = try XCTUnwrap(record.frames["pluginCenter"])
                XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(form))
                try self.capture(host, "community-source-" + lang)
                session.showingSubscription = false
            }
            let v1 = f.work(), v2 = f.work(1), clock = f.work(clock: true)
            try await f.publish(1, [v1])
            f.install(v1)
            try await f.publish(2, [v2, clock])
            session.statusMessage = nil
            try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                try self.assertRows(record, ids: [clock.id, v1.id])
                let bar = try XCTUnwrap(record.frames["pluginCommunityBar"])
                let viewport = try XCTUnwrap(record.frames["pluginList"])
                XCTAssertLessThanOrEqual(bar.maxY, viewport.minY)
                XCTAssertLessThanOrEqual(bar.width, viewport.width + 1)
                try self.capture(host, "community-catalog-" + lang)
                session.openDetail(v1.id, in: f.store.library)
                self.settle(host)
                try self.assertDetail(record, installed: true)
                try self.capture(host, "community-detail-" + lang)
                session.previewSubscription(v2, library: f.store.library)
                self.settle(host)
                try self.assertImportPreview(record)
                try self.capture(host, "community-update-" + lang)
                session.cancelImport()
                session.showingSubscription = true
                self.settle(host)
                XCTAssertNotNil(record.frames["pluginSourceForm"])
                try self.capture(host, "community-manage-" + lang)
            }
        }
    }

    func testLiveSystemStripStartsAndStopsAndOfficialDetailFits() throws {
        try requireRendering()
        let f = try CommunityFixture()
        defer { f.finish() }
        let official = try OfficialPluginCatalog.load()
        for entry in official.entries where entry.manifest.category == .system {
            f.session.addOfficial(entry, in: f.store, expecting: f.store.library)
        }
        let items = f.store.library.overview
        XCTAssertEqual(items.count, 4)
        let original = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        for (language, scheme) in [("zh", ColorScheme.dark), ("en", .light)] {
            var arguments = original
            arguments["appLanguage"] = language
            UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            let model = StatusStripModel()
            let strip = StatusStripFixture(items: items, model: model)
            let monitor = SystemStatusMonitor.shared
            let size = PanelPluginStrip.height(count: 4, width: 580)
            try render(strip, scheme: scheme, width: 580, height: size) { host, record in
                let deadline = ContinuousClock.now.advanced(by: .seconds(3))
                while monitor.ready.count != 4 && ContinuousClock.now < deadline { self.settle(host) }
                XCTAssertEqual(monitor.ready, Set(PanelSystemMetric.allCases))
                for item in items {
                    let outer = try XCTUnwrap(record.frames["pluginOverview-" + item.id.rawValue])
                    let inner = try XCTUnwrap(record.frames["pluginFace-" + item.id.rawValue])
                    XCTAssertTrue(outer.insetBy(dx: -1, dy: -1).contains(inner))
                }
                self.settle(host)
                try self.capture(host, "system-live-" + language)
                model.active = false
                self.settle(host)
                XCTAssertTrue(monitor.ready.isEmpty)
                XCTAssertEqual(monitor.reading, MacSystemReading())
            }
            let center = PanelPluginCenter(store: f.store, session: f.session, header: {
                HStack { Text(L10n.pluginMarket).font(.headline); Spacer() }.padding(.horizontal, 16).frame(height: 48)
            })
            f.session.tab = .discover
            f.session.statusMessage = nil
            try render(center, scheme: scheme, width: 520, height: 440) { host, record in
                try self.assertOfficialShelf(record)
                try self.capture(host, "system-installed-" + language)
                for item in items {
                    f.session.openInstalledDetail(item.id, in: f.store.library)
                    self.settle(host)
                    try self.assertDetail(record, installed: true)
                    f.session.closeDetail()
                    self.settle(host)
                }
                try self.assertRows(record, ids: items.map(\.id))
                try self.capture(host, "system-managed-" + language)
            }
        }
    }

    private func scrollView(_ view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.scrollView($0) }.first
    }

    func testScrollingSystemCardOutOfViewStopsSamplingUntilItReturns() throws {
        try requireRendering()
        let monitor = SystemStatusMonitor {
            { _ in MacSystemReading(batteryPercent: 70) }
        }
        let content = ScrollView {
            VStack {
                LiveSystemStatus(metric: .battery, active: true, compact: false, monitor: monitor)
                    .frame(width: 300, height: 60)
                Color.clear.frame(height: 500)
            }
        }
        try render(content, scheme: .dark, width: 320, height: 140) { host, _ in
            let scroll = try XCTUnwrap(self.scrollView(host))
            let document = try XCTUnwrap(scroll.documentView)
            XCTAssertEqual(monitor.ready, [.battery])
            document.scroll(NSPoint(x: 0, y: 260))
            scroll.reflectScrolledClipView(scroll.contentView)
            self.settle(host)
            XCTAssertTrue(monitor.ready.isEmpty)
            document.scroll(.zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            self.settle(host)
            XCTAssertEqual(monitor.ready, [.battery])
        }
    }

    func testMoreWorksScrollAndSearchReachBothSamples() throws {
        try requireRendering()
        let f = try CommunityFixture()
        defer { f.finish() }
        let center = PanelPluginCenter(store: f.store, session: f.session) {
            Text(L10n.pluginMarket).font(.headline).frame(height: 48)
        }
        try render(center, scheme: .dark, width: 520, height: 440) { host, record in
            let viewport = try XCTUnwrap(record.frames["pluginList"])
            let action = try XCTUnwrap(record.frames["pluginShowMore"])
            XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(action))
            let scroll = try XCTUnwrap(self.scrollView(host))
            let document = try XCTUnwrap(scroll.documentView)
            document.scroll(NSPoint(x: 0, y: max(0, document.bounds.height - scroll.contentView.bounds.height)))
            scroll.reflectScrolledClipView(scroll.contentView)
            self.settle(host)
            try self.assertRows(record, ids: self.sampleIDs)
            for id in self.sampleIDs {
                let row = try XCTUnwrap(record.frames["pluginRow-" + id.rawValue])
                XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(row), "示例未完整显示 \(row) / \(viewport)")
            }
            try self.capture(host, "discover-scrolled")
            f.session.query = "RAM"
            self.settle(host)
            try self.assertRows(record, ids: [.builtin(.memory)])
            try self.capture(host, "official-search")
        }
    }

    func testBothCardsAndPinnedLinesFitNarrowWidths() throws {
        try requireRendering()
        let entries: [InstalledPanelPlugin] = [
            .builtin(.dualClock(first: "America/Argentina/Buenos_Aires", second: "Pacific/Kiritimati")),
            .builtin(.countdown(title: String(repeating: "长", count: 40),
                                deadline: Date().addingTimeInterval(86_400 * 103 + 7500)))
        ]
        for width: CGFloat in [144, 304, 520, 540, 784] {
            let height = PanelPluginStrip.height(count: entries.count, width: width)
            let strip = PanelPluginStrip(items: entries, width: width, active: false, open: { _ in })
            try render(strip, scheme: .dark, width: width, height: height) { host, record in
                let clock = try XCTUnwrap(record.frames["pluginOverview-xnook.world-clock"])
                let countdown = try XCTUnwrap(record.frames["pluginOverview-xnook.countdown"])
                XCTAssertFalse(clock.intersects(countdown))
                if width >= PanelPluginStripLayout.twoColumnThreshold {
                    XCTAssertEqual(clock.minY, countdown.minY, accuracy: 0.6)
                    XCTAssertLessThan(clock.maxX, countdown.minX)
                } else {
                    XCTAssertGreaterThan(countdown.minY, clock.maxY - 0.6)
                }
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
            let line = PinnedPluginLine(entry: entry, active: false)
            try render(line, scheme: .dark, width: 112, height: 18) { host, record in
                let frame = try XCTUnwrap(record.frames["pluginPinned-" + entry.id.rawValue])
                XCTAssertLessThanOrEqual(frame.width, 112.5)
                XCTAssertLessThanOrEqual(frame.height, 18.5)
                try self.capture(host, "pinned-" + entry.id.rawValue)
            }
        }
    }

    func testStripLayout3To6CardsAt539540541AndPinnedLines() throws {
        try requireRendering()
        let now = PanelPluginConfiguration.minute(Date())
        var entries: [InstalledPanelPlugin] = [
            .builtin(.dualClock(first: "Europe/London", second: "Asia/Tokyo")),
            .builtin(.countdown(title: "项目交付", deadline: now.addingTimeInterval(7 * 86_400)))
        ]
        for index in 1...4 {
            let manifest = makeManifest(id: "alice.work-\(index)", version: "1.0.0", kind: .countdown,
                                        name: "作者作品 \(index)", author: "Alice",
                                        summary: "用于验证概览多卡片排版的声明式作品。",
                                        defaults: .countdown(title: "项目 \(index)", days: index * 2))
            entries.append(InstalledPanelPlugin(
                manifest: manifest,
                configuration: .countdown(title: "项目 \(index)",
                                          deadline: now.addingTimeInterval(Double(index * 2) * 86_400))))
        }
        let spacing = PanelPluginStripLayout.spacing
        let cardHeight = PanelPluginStripLayout.cardHeight
        for width: CGFloat in [539, 540, 541] {
            for count in 3...6 {
                let layout = PanelPluginStripLayout.resolve(count: count, width: width)
                let height = PanelPluginStrip.height(count: count, width: width)
                XCTAssertEqual(height, layout.height)
                let items = Array(entries.prefix(count))
                let strip = PanelPluginStrip(items: items, width: width, active: false, open: { _ in })
                try render(strip, scheme: .dark, width: width, height: height) { host, record in
                    let surface = try XCTUnwrap(record.frames["pluginStrip"])
                    XCTAssertEqual(surface.width, width, accuracy: 0.6)
                    XCTAssertEqual(surface.height, height, accuracy: 0.6)
                    var cards: [CGRect] = []
                    let rows = layout.rowRanges()
                    for (index, entry) in items.enumerated() {
                        let card = try XCTUnwrap(record.frames["pluginOverview-" + entry.id.rawValue],
                                                 "\(count) cards @ \(width): 缺少 \(entry.id.rawValue) 的帧 \(record.frames.keys)")
                        let rowIndex = index / layout.columns
                        let column = index % layout.columns
                        let rowWidth = layout.width(ofRow: rows[rowIndex])
                        let expected = CGRect(x: CGFloat(column) * (rowWidth + spacing),
                                              y: CGFloat(rowIndex) * (cardHeight + spacing),
                                              width: rowWidth, height: cardHeight)
                        XCTAssertEqual(card.minX, expected.minX, accuracy: 0.75, "\(count)@\(width) \(entry.id) x")
                        XCTAssertEqual(card.minY, expected.minY, accuracy: 0.75, "\(count)@\(width) \(entry.id) y")
                        XCTAssertEqual(card.width, expected.width, accuracy: 0.75, "\(count)@\(width) \(entry.id) w")
                        XCTAssertEqual(card.height, expected.height, accuracy: 0.75, "\(count)@\(width) \(entry.id) h")
                        XCTAssertTrue(surface.insetBy(dx: -0.6, dy: -0.6).contains(card))
                        let face = try XCTUnwrap(record.frames["pluginFace-" + entry.id.rawValue])
                        XCTAssertTrue(card.insetBy(dx: -0.6, dy: -0.6).contains(face))
                        for other in cards {
                            XCTAssertFalse(card.insetBy(dx: 0.5, dy: 0.5).intersects(other),
                                           "\(count)@\(width): \(card) 与 \(other) 重叠")
                        }
                        cards.append(card)
                    }
                    if count % 2 == 1 && layout.columns == 2 {
                        let last = try XCTUnwrap(cards.last)
                        XCTAssertEqual(last.width, width, accuracy: 0.75)
                    }
                    if width == 540 || (width == 539 && count == 4) || (width == 541 && count == 5) {
                        try self.capture(host, "strip-grid-\(count)-w\(Int(width))")
                    }
                }
            }
        }
        for entry in entries {
            let line = PinnedPluginLine(entry: entry, active: false)
            try render(line, scheme: .dark, width: 112, height: 18) { host, record in
                let frame = try XCTUnwrap(record.frames["pluginPinned-" + entry.id.rawValue])
                XCTAssertLessThanOrEqual(frame.width, 112.5)
                XCTAssertLessThanOrEqual(frame.height, 18.5)
            }
        }
        let first = PinnedPluginLine(entry: entries[0], active: false)
        try render(first, scheme: .dark, width: 168, height: 18) { host, record in
            XCTAssertNotNil(record.frames["pluginPinned-xnook.world-clock"])
            try self.capture(host, "pinned-world-clock")
        }
        let imported = PinnedPluginLine(entry: entries[3], active: false)
        try render(imported, scheme: .dark, width: 168, height: 18) { host, record in
            XCTAssertNotNil(record.frames["pluginPinned-alice.work-2"])
            try self.capture(host, "pinned-alice-work-2")
        }
    }

    // MARK: - 断言

    /// 列表区域是可滚动容器：条目必须水平对齐在视口内、按顺序排列且互不重叠；
    /// 超出视口底部的部分允许滚动查看。
    private func assertOfficialShelf(_ record: PluginGeometry) throws {
        let viewport = try XCTUnwrap(record.frames["pluginList"])
        let shelf = try XCTUnwrap(record.frames["officialShelf"])
        XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(shelf), "官方插件超出首屏 \(shelf) / \(viewport)")
        let ids = builtinIDs + PanelSystemMetric.allCases.map { PanelPluginWorkID.builtin($0.kind) }
        var tiles: [CGRect] = []
        for (i, id) in ids.enumerated() {
            let tile = try XCTUnwrap(record.frames["pluginRow-" + id.rawValue])
            XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(tile))
            XCTAssertGreaterThan(tile.width, 210)
            XCTAssertGreaterThanOrEqual(tile.height, 52)
            XCTAssertFalse(tiles.contains { $0.intersects(tile) })
            if i % 2 == 1 {
                XCTAssertEqual(tile.midY, tiles[i - 1].midY, accuracy: 1)
                XCTAssertGreaterThan(tile.minX, tiles[i - 1].maxX)
            } else if i > 0 {
                XCTAssertGreaterThan(tile.minY, tiles[i - 2].maxY)
            }
            tiles.append(tile)
        }
    }

    private func assertRows(_ record: PluginGeometry, ids: [PanelPluginWorkID]) throws {
        let viewport = try XCTUnwrap(record.frames["pluginList"], "缺少插件列表视口 \(record.frames.keys)")
        var ordered: [CGRect] = []
        for id in ids {
            let row = try XCTUnwrap(record.frames["pluginRow-" + id.rawValue], "缺少条目 \(id.rawValue)")
            XCTAssertGreaterThanOrEqual(row.minX, viewport.minX - 1, "\(id): \(row) 超出 \(viewport)")
            XCTAssertLessThanOrEqual(row.maxX, viewport.maxX + 1, "\(id): \(row) 超出 \(viewport)")
            XCTAssertGreaterThanOrEqual(row.minY, viewport.minY - 1, "\(id): \(row) 超出 \(viewport)")
            XCTAssertLessThanOrEqual(row.width, viewport.width + 1, "\(id): \(row) 宽于 \(viewport)")
            ordered.append(row)
        }
        for (previous, next) in zip(ordered, ordered.dropFirst()) {
            XCTAssertLessThanOrEqual(previous.maxY, next.minY + 1, "行顺序重叠：\(previous) / \(next)")
        }
        for id in ids {
            if let viewport = record.frames["pluginList"] {
                let row = try XCTUnwrap(record.frames["pluginRow-" + id.rawValue])
                XCTAssertTrue(row.minY < viewport.maxY, "\(id) 应在视口起始位置可见")
                break
            }
        }
    }

    private func assertDetail(_ record: PluginGeometry, installed: Bool) throws {
        let detail = try XCTUnwrap(record.frames["pluginDetail"])
        let content = try XCTUnwrap(record.frames["pluginDetailContent"])
        XCTAssertGreaterThanOrEqual(content.minX, detail.minX - 1)
        XCTAssertLessThanOrEqual(content.maxX, detail.maxX + 1)
        XCTAssertGreaterThanOrEqual(content.minY, detail.minY - 1)
        let section: CGRect
        if installed {
            section = try XCTUnwrap(record.frames["pluginDetailInstalled"])
            XCTAssertNil(record.frames["pluginDetailAddSection"])
        } else {
            section = try XCTUnwrap(record.frames["pluginDetailAddSection"])
            XCTAssertNil(record.frames["pluginDetailInstalled"])
        }
        XCTAssertGreaterThanOrEqual(section.minX, content.minX - 1)
        XCTAssertLessThanOrEqual(section.maxX, content.maxX + 1)
        XCTAssertGreaterThanOrEqual(section.minY, content.minY - 1)
        XCTAssertLessThanOrEqual(section.maxY, detail.maxY + 1, "详情页操作区应完整落在首屏视口内：\(section) / \(detail)")
    }

    private func assertImportPreview(_ record: PluginGeometry) throws {
        let preview = try XCTUnwrap(record.frames["pluginImportPreview"])
        let footer = try XCTUnwrap(record.frames["pluginImportFooter"])
        let surface = try XCTUnwrap(record.frames["pluginCenter"])
        XCTAssertGreaterThanOrEqual(preview.minX, surface.minX - 1)
        XCTAssertLessThanOrEqual(preview.maxX, surface.maxX + 1)
        XCTAssertGreaterThanOrEqual(preview.minY, surface.minY - 1)
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(footer))
        XCTAssertLessThanOrEqual(preview.minY, footer.minY + 1)
    }

    private func assertEditor(_ record: PluginGeometry, form: String) throws {
        let surface = try XCTUnwrap(record.frames["pluginCenter"])
        let fields = try XCTUnwrap(record.frames[form])
        let footer = try XCTUnwrap(record.frames["pluginEditorFooter"])
        XCTAssertGreaterThanOrEqual(fields.minX, surface.minX - 1)
        XCTAssertLessThanOrEqual(fields.maxX, surface.maxX + 1)
        XCTAssertGreaterThanOrEqual(fields.minY, surface.minY - 1)
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(footer))
        XCTAssertLessThanOrEqual(fields.minY, footer.minY + 1)
    }

    private func assertCreatorForm(_ record: PluginGeometry) throws {
        let form = try XCTUnwrap(record.frames["pluginCreatorForm"])
        let preview = try XCTUnwrap(record.frames["pluginCreatorPreview"])
        let footer = try XCTUnwrap(record.frames["pluginCreatorFooter"])
        let surface = try XCTUnwrap(record.frames["pluginCenter"])
        XCTAssertGreaterThanOrEqual(form.minX, surface.minX - 1)
        XCTAssertLessThanOrEqual(form.maxX, surface.maxX + 1)
        XCTAssertGreaterThanOrEqual(form.minY, surface.minY - 1)
        XCTAssertGreaterThanOrEqual(preview.minX, form.minX - 1)
        XCTAssertLessThanOrEqual(preview.maxX, form.maxX + 1)
        XCTAssertGreaterThanOrEqual(preview.minY, form.minY - 1)
        XCTAssertLessThanOrEqual(preview.minY, footer.minY + 1)
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(footer))
    }

    private func assertCreatorReview(_ record: PluginGeometry) throws {
        let fields = try XCTUnwrap(record.frames["pluginExportReviewFields"])
        let footer = try XCTUnwrap(record.frames["pluginCreatorFooter"])
        let surface = try XCTUnwrap(record.frames["pluginCenter"])
        XCTAssertNil(record.frames["pluginCreatorForm"])
        XCTAssertGreaterThanOrEqual(fields.minX, surface.minX - 1)
        XCTAssertLessThanOrEqual(fields.maxX, surface.maxX + 1)
        XCTAssertGreaterThanOrEqual(fields.minY, surface.minY - 1)
        XCTAssertLessThanOrEqual(fields.maxY, footer.minY + 1, "导出字段表不应被底栏裁切：\(fields) / \(footer)")
        XCTAssertTrue(surface.insetBy(dx: -1, dy: -1).contains(footer))
    }

    // MARK: - 工具

    private func makeManifest(id: String, version: String, kind: PanelPluginKind, name: String,
                              author: String, summary: String, defaults: PanelPluginDefaultConfiguration,
                              capabilities: [PanelPluginCapability]? = nil,
                              icon: String? = nil, license: String? = "CC BY 4.0") -> PanelPluginManifest {
        PanelPluginManifest(
            id: PanelPluginWorkID(rawValue: id)!, name: name, nameEN: nil,
            version: PanelPluginVersion(string: version)!, author: author, summary: summary, summaryEN: nil,
            icon: icon ?? kind.icon, kind: kind, category: kind.category,
            minimumHostVersion: PanelPluginHost.currentVersion,
            capabilities: capabilities ?? kind.requiredCapabilities, license: license,
            defaultConfiguration: defaults)
    }

    private func requireRendering() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证插件界面")
        }
        _ = NSApplication.shared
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

@MainActor @Observable
private final class StatusStripModel {
    var active = true
}

private struct StatusStripFixture: View {
    let items: [InstalledPanelPlugin]
    let model: StatusStripModel

    var body: some View {
        PanelPluginStrip(items: items, width: 580, active: model.active, open: { _ in })
    }
}
