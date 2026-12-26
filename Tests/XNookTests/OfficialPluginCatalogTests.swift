import XCTest
@testable import XNook

@MainActor
final class OfficialPluginCatalogTests: XCTestCase {
    func testCustomOfficialInstallAppearsInOverviewAndLaterEditsRespectPlacement() throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        f.session.edit(.dualClock, library: f.store.library)
        f.session.save(to: f.store)
        XCTAssertEqual(f.store.library.overview.map(\.id), [.builtinWorldClock])
        try f.apply(.overview(.builtinWorldClock, false))
        f.session.edit(.builtinWorldClock, library: f.store.library)
        f.session.draft?.swapCities()
        f.session.save(to: f.store)
        XCTAssertTrue(f.store.library.overview.isEmpty)
    }

    func testEnglishCountdownPreviewDefaultsAndSavedTitleAgree() throws {
        let old = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { UserDefaults.standard.setVolatileDomain(old, forName: UserDefaults.argumentDomain) }
        var args = old
        args["appLanguage"] = "zh"
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        let fixture = try CommunityFixture()
        defer { fixture.finish() }
        fixture.session.loadSamplesIfNeeded()
        let item = try XCTUnwrap(fixture.session.official?.entries.first { $0.manifest.kind == .countdown })
        args["appLanguage"] = "en"
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        let manifest = item.manifest
        let now = Date()
        fixture.session.addOfficial(item, in: fixture.store, expecting: fixture.store.library, now: now)
        XCTAssertNil(fixture.session.errorMessage)
        XCTAssertEqual(fixture.store.library.plugin(item.id)?.configuration, manifest.initialConfiguration(now: now))
        let config = try XCTUnwrap(manifest.initialConfiguration(now: now))
        guard case .countdown(let title, _) = config else { return XCTFail() }
        XCTAssertEqual(title, "Project launch")
        XCTAssertTrue(manifest.defaultSummary.contains(title))
        args["appLanguage"] = "zh"
        UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        XCTAssertEqual(fixture.store.library.plugin(item.id)?.configuration, config)
    }

    func testInitialCatalogIsAvailableOfflineAndDistinctFromCommunity() async throws {
        let fixture = try CommunityFixture()
        defer { fixture.finish() }
        let session = fixture.session
        let works = try OfficialPluginCatalog.load()
        let expected = ["xnook.world-clock", "xnook.countdown", "xnook.status.cpu", "xnook.status.memory",
                        "xnook.status.battery", "xnook.status.network"]
        XCTAssertEqual(works.entries.map(\.id.rawValue), expected)
        XCTAssertEqual(works.works.count, 6)
        for entry in works.entries where entry.manifest.kind.systemMetric != nil {
            XCTAssertEqual(entry.manifest.minimumHostVersion.description, "1.6.8")
        }
        session.loadSamplesIfNeeded()
        await fixture.feed.restore(in: fixture.store)
        XCTAssertFalse(fixture.feed.configured)
        XCTAssertNil(fixture.feed.failure)
        XCTAssertEqual(session.visibleEntries(library: fixture.store.library).prefix(6).map(\.id.rawValue), expected)
        XCTAssertTrue(fixture.store.library.installed.isEmpty)
        XCTAssertNil(fixture.defaults.object(forKey: PanelPluginStore.storageKey))
        session.category = .system
        XCTAssertEqual(session.visibleEntries(library: fixture.store.library).map(\.id.rawValue), Array(expected.suffix(4)))
        for (words, kind) in [("处理器 cpu", PanelPluginKind.cpu), ("system ram", .memory),
                              ("电源 battery", .battery), ("官方 Wi-Fi", .network)] {
            session.query = words
            XCTAssertEqual(session.visibleEntries(library: fixture.store.library).map(\.manifest.kind), [kind])
        }
        session.query = ""
        session.category = nil
        try await fixture.publish(1, [fixture.work()])
        XCTAssertEqual(session.visibleEntries(library: fixture.store.library).prefix(6).map(\.id.rawValue), expected)
        session.tab = .community
        XCTAssertEqual(session.visibleEntries(library: fixture.store.library).map(\.id), [fixture.work().id])
    }

    func testOfficialIndexRejectsDuplicateUnknownOrIncompleteRegistration() throws {
        let bundle = Bundle.module
        let url = try XCTUnwrap(bundle.url(forResource: "OfficialPlugins", withExtension: "json"))
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        for (from, to) in [("xnook.status.cpu", "xnook.status.memory"), ("xnook.status.cpu", "other.cpu"),
                           ("\"version\": 1", "\"version\": 2")] {
            let bad = json.replacingOccurrences(of: from, with: to)
            XCTAssertNotEqual(json, bad)
            XCTAssertThrowsError(try OfficialPluginCatalog.decode(Data(bad.utf8)))
        }
        XCTAssertThrowsError(try OfficialPluginCatalog.decode(Data(#"{"version":1,"works":[]}"#.utf8)))
    }

    func testOneClickAddsAndManagesAllSixWithoutReplacingPriorPinOrCustomWork() throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let own = f.work()
        try f.apply(.install(own, origin: .imported))
        try f.apply(.pin(own.id, true))
        let prior = f.store.library
        for entry in try OfficialPluginCatalog.load().entries {
            let snapshot = f.store.library
            f.session.openDetail(entry.id, in: snapshot)
            f.session.addOfficial(entry, in: f.store, expecting: snapshot)
            XCTAssertNil(f.session.errorMessage)
            XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.id, entry.id)
            f.session.closeDetail()
            let installed = try XCTUnwrap(f.store.library.plugin(entry.id))
            XCTAssertTrue(installed.enabled && installed.inOverview)
            XCTAssertEqual(installed.origin, .builtin)
            XCTAssertEqual(f.store.library.pinnedID, own.id)
            f.session.addOfficial(entry, in: f.store, expecting: snapshot)
            XCTAssertNotNil(f.session.errorMessage)
            XCTAssertEqual(f.store.library.plugin(entry.id), installed)
        }
        XCTAssertEqual(f.store.library.overview.count, 6)
        let restarted = PanelPluginStore(defaults: f.defaults)
        XCTAssertEqual(restarted.library, f.store.library)
        for metric in PanelSystemMetric.allCases {
            let id = PanelPluginWorkID.builtin(metric.kind)
            XCTAssertEqual(restarted.library.plugin(id)?.configuration, .systemStatus(metric: metric))
            f.session.edit(id, library: f.store.library)
            XCTAssertNil(f.session.draft)
            XCTAssertEqual(f.session.detailID, id)
            f.session.request(.pin(id, true), in: f.store, expecting: f.store.library)
            f.session.confirm(try XCTUnwrap(f.session.confirmation), in: f.store)
            XCTAssertEqual(f.store.library.pinnedID, id)
            try f.apply(.enable(id, false))
            XCTAssertNil(f.store.library.pinnedID)
            XCTAssertFalse(f.store.library.overview.contains { $0.id == id })
            try f.apply(.enable(id, true))
            XCTAssertTrue(f.store.library.overview.contains { $0.id == id })
            try f.apply(.pin(own.id, true))
        }
        for item in f.store.library.overview { try f.apply(.remove(item.id)) }
        XCTAssertEqual(f.store.library, prior)
    }

    func testACommunityManifestCannotPromoteItselfOrRequestSystemMetrics() throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        for metric in PanelSystemMetric.allCases {
            var manifest = PanelPluginManifest.builtin(metric.kind)
            let builtin = manifest
            try builtin.validate(allowReserved: true)
            XCTAssertThrowsError(try builtin.encoded())
            XCTAssertThrowsError(try f.apply(.install(builtin, origin: .imported)))
            manifest.id = f.work().id
            XCTAssertThrowsError(try PanelPluginManifest.decode(JSONEncoder().encode(manifest)))
            XCTAssertThrowsError(try f.apply(.install(manifest, origin: .community(f.source.identity))))
            manifest = builtin
            manifest.author = "Other"
            XCTAssertThrowsError(try f.apply(.install(manifest, origin: .builtin)))
        }
        var external = f.work()
        external.capabilities.append(.systemStatus)
        XCTAssertThrowsError(try external.validate())
        external = f.work()
        external.category = .system
        XCTAssertThrowsError(try external.validate())
        XCTAssertTrue(f.store.library.installed.isEmpty)
    }

    func testAddingFromAnotherWindowCannotOverwriteAnEditedLibrary() throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let before = f.store.library
        let other = PanelPluginStore(defaults: f.defaults)
        try other.perform(.install(f.work(), origin: .imported), expecting: before)
        let item = try XCTUnwrap(OfficialPluginCatalog.load().entries.first)
        f.session.addOfficial(item, in: f.store, expecting: before)
        XCTAssertNotNil(f.session.errorMessage)
        XCTAssertEqual(f.store.library, other.library)
    }
}
