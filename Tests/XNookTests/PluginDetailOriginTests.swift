import XCTest
@testable import XNook

@MainActor
final class PluginDetailOriginTests: XCTestCase {
    private func workSharingSampleID(in f: CommunityFixture) throws -> PanelPluginManifest {
        f.session.loadSamplesIfNeeded()
        var work = f.work()
        work.id = try XCTUnwrap(f.session.samples.first?.id)
        return work
    }

    func testAddedDetailDoesNotFallBackToSampleAfterRemovalInAnotherWindow() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let work = try workSharingSampleID(in: f)
        try await f.publish(1, [work])
        f.install(work)
        let watcher = PanelPluginStore(defaults: f.defaults)
        f.session.openInstalledDetail(work.id, in: watcher.library)
        XCTAssertEqual(f.session.detailEntry(library: watcher.library)?.manifest, work)

        try f.apply(.remove(work.id))
        watcher.reload()
        XCTAssertNil(f.session.detailEntry(library: watcher.library))
        XCTAssertTrue(f.session.visibleEntries(library: watcher.library).isEmpty)
    }

    func testCommunityDetailDoesNotBecomeSampleWhenSubscriptionDisconnects() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let work = try workSharingSampleID(in: f)
        try await f.publish(1, [work])
        f.session.tab = .community
        f.session.openDetail(work.id, in: f.store.library)
        XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.manifest, work)

        try f.feed.disconnect(in: f.store)
        XCTAssertNil(f.session.detailEntry(library: f.store.library))
        XCTAssertTrue(f.session.visibleEntries(library: f.store.library).contains { $0.id == work.id && $0.origin == .sample })
    }

    func testRemovalDoesNotSwitchInstalledDetailToSamePublisherCatalogEntry() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let work = f.work()
        try await f.publish(1, [work])
        f.install(work)
        f.session.tab = .community
        f.session.openDetail(work.id, in: f.store.library)
        XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.manifest, work)

        try f.apply(.remove(work.id))
        XCTAssertNil(f.session.detailEntry(library: f.store.library))
        XCTAssertEqual(f.session.visibleEntries(library: f.store.library).first?.manifest, work)
    }

    func testLocalUpdateInvalidatesOtherWindowButExplicitRollbackRestoresSubscriptionDetail() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let original = f.work(), local = f.work(1)
        try await f.publish(1, [original])
        f.install(original)
        let watcher = PanelPluginSession(community: f.feed)
        watcher.openInstalledDetail(original.id, in: f.store.library)
        XCTAssertEqual(watcher.detailEntry(library: f.store.library)?.manifest, original)

        f.session.importManifest(local, sourceName: "update.json", origin: .imported, library: f.store.library)
        f.session.confirmImport(in: f.store)
        XCTAssertNil(watcher.detailEntry(library: f.store.library))
        f.session.openInstalledDetail(local.id, in: f.store.library)
        XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.origin, .imported)

        f.session.request(.rollback(local.id), in: f.store, expecting: f.store.library)
        f.session.confirm(try XCTUnwrap(f.session.confirmation), in: f.store)
        let restored = try XCTUnwrap(f.session.detailEntry(library: f.store.library))
        XCTAssertEqual(restored.origin, f.feed.origin)
        XCTAssertEqual(restored.manifest, original)
    }
}
