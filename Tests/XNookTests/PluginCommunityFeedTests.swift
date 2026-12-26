import CryptoKit
import XCTest
@testable import XNook

private final class CommunityTestDefaults: UserDefaults {
    var rejectChanges = false
    var rejectedKey: String?

    override func set(_ value: Any?, forKey defaultName: String) {
        if !rejectChanges && rejectedKey != defaultName { super.set(value, forKey: defaultName) }
    }

    override func removeObject(forKey defaultName: String) {
        if !rejectChanges { super.removeObject(forKey: defaultName) }
    }
}

/// 只传输本地生成的签名样本，测试套件和使用者的订阅、插件库互不影响。
@MainActor
final class CommunityFixture {
    private let suite = "XNookTests.Community.\(UUID())"
    let defaults: UserDefaults
    let cache = PluginCommunityCache(directory: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let key = Curve25519.Signing.PrivateKey()
    let source: PluginCommunitySource
    let store: PanelPluginStore
    private let server = Server()
    lazy var feed = makeFeed()
    lazy var session = PanelPluginSession(community: feed)

    private actor Server {
        var data: Data?
        func respond(with data: Data?) { self.data = data }
        func next() throws -> Data {
            guard let data else { throw URLError(.notConnectedToInternet) }
            return data
        }
    }

    init() throws {
        defaults = try XCTUnwrap(CommunityTestDefaults(suiteName: suite))
        store = PanelPluginStore(defaults: defaults)
        source = try PluginCommunitySource(address: "https://community.example.org/catalog.json",
                                           encodedKey: key.publicKey.rawRepresentation.base64EncodedString())
    }

    func finish() {
        try? feed.activeCache?.clear()
        defaults.removePersistentDomain(forName: suite)
    }

    func makeFeed() -> PluginCommunityFeed {
        PluginCommunityFeed(defaults: defaults, cache: cache, fetch: { [server] _ in try await server.next() })
    }

    func work(_ minor: Int = 0, clock: Bool = false) -> PanelPluginManifest {
        var work = PanelPluginManifest.builtin(clock ? .dualClock : .countdown)
        work.id = PanelPluginWorkID(rawValue: clock ? "atlas.worldtime" : "atlas.delivery")!
        work.version = PanelPluginVersion(major: 1, minor: minor, patch: 0)
        work.name = clock ? "团队双城时钟" : "项目交付倒计时"
        work.nameEN = clock ? "Team Clocks" : "Project Countdown"
        work.author = "Atlas"
        return work
    }

    func catalog(_ revision: Int, _ works: [PanelPluginManifest], revoked: [PanelPluginManifest] = []) throws -> Data {
        let entries: [[String: Any]] = try works.map { work in
            let bytes = try work.encoded()
            return ["manifest": bytes.base64EncodedString(), "size": bytes.count,
                    "sha256": PluginCommunityCatalog.sha256(of: bytes),
                    "publishedOn": work.kind == .dualClock ? "2026-12-10" : "2026-12-05",
                    "updatedOn": work.kind == .dualClock ? "2026-12-10" : "2026-12-20"]
        }
        let withdrawals = revoked.map { ["id": $0.id.rawValue, "version": $0.version.description, "reason": "请更新到修复版"] }
        let body = try JSONSerialization.data(withJSONObject: [
            "formatVersion": 1, "revision": revision, "entries": entries, "revoked": withdrawals
        ], options: [.sortedKeys])
        return try JSONSerialization.data(withJSONObject: [
            "payload": body.base64EncodedString(), "signature": try key.signature(for: body).base64EncodedString()
        ], options: [.sortedKeys])
    }

    func fetch(_ data: Data?, into target: PluginCommunityFeed? = nil) async {
        await server.respond(with: data)
        await (target ?? feed).refresh(source, in: store)
    }

    func publish(_ revision: Int, _ works: [PanelPluginManifest], revoked: [PanelPluginManifest] = []) async throws {
        await fetch(try catalog(revision, works, revoked: revoked))
        XCTAssertNil(feed.failure)
        XCTAssertEqual(feed.catalog?.revision, revision)
    }

    func install(_ work: PanelPluginManifest) {
        session.previewSubscription(work, library: store.library)
        XCTAssertEqual(session.pendingImport?.manifest, work)
        session.confirmImport(in: store)
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(store.library.plugin(work.id)?.manifest, work)
    }

    func apply(_ change: PanelPluginLibrary.Change) throws {
        try store.perform(change, expecting: store.library)
    }
}

@MainActor
final class PluginCommunityFeedTests: XCTestCase {
    func testPreviewUpdateAndRollbackRetainPlacementAndEditedConfiguration() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let v1 = f.work(), v2 = f.work(1)
        try await f.publish(1, [v1])
        f.session.previewSubscription(v1, library: f.store.library)
        f.session.cancelImport()
        XCTAssertTrue(f.store.library.installed.isEmpty)
        f.install(v1)
        let deadline = PanelPluginConfiguration.minute(Date().addingTimeInterval(3600))
        let custom = PanelPluginConfiguration.countdown(title: "我的计划", deadline: deadline)
        try f.apply(.edit(v1.id, custom))
        try f.apply(.overview(v1.id, true))
        try f.apply(.pin(v1.id, true))
        let saved = f.store.library
        try await f.publish(2, [v2])
        XCTAssertEqual(saved, f.store.library)
        f.session.openInstalledDetail(v1.id, in: saved)
        XCTAssertEqual(f.session.tab, .added)
        XCTAssertEqual(f.session.detailID, v1.id)
        f.session.onlyUpdates = true
        XCTAssertEqual(f.session.visibleEntries(library: saved).map(\.id), [v1.id])
        f.install(v2)
        XCTAssertTrue(f.session.visibleEntries(library: f.store.library).isEmpty)
        XCTAssertEqual(f.store.library.pinned?.manifest, v2)
        XCTAssertEqual(f.store.library.overview.first?.configuration, saved.pinned?.configuration)
        try f.apply(.rollback(v1.id))
        XCTAssertEqual(saved, f.store.library)
        let savedCache = try XCTUnwrap(f.feed.activeCache)
        try f.feed.disconnect(in: f.store)
        XCTAssertNil(try savedCache.read())
        XCTAssertFalse(f.feed.configured)
        XCTAssertEqual(PanelPluginStore(defaults: f.defaults).library, saved)
    }

    func testDelistingRetainsPinAndWithdrawalDisablesOnlyMatchingVersion() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let v1 = f.work(), v2 = f.work(1)
        try await f.publish(1, [v1])
        f.install(v1)
        try f.apply(.pin(v1.id, true))
        try await f.publish(2, [])
        XCTAssertEqual(f.store.library.pinned?.id, v1.id)
        let before = try JSONEncoder().encode(f.store.library).count
        try await f.publish(3, [v2], revoked: [v1])
        XCTAssertLessThanOrEqual(try JSONEncoder().encode(f.store.library).count, before)
        XCTAssertNil(f.store.library.pinnedID)
        XCTAssertEqual(PanelPluginStore(defaults: f.defaults).library.plugin(v1.id)?.withdrawn, true)
        XCTAssertThrowsError(try f.apply(.enable(v1.id, true)))
        f.install(v2)
        XCTAssertEqual(f.store.library.plugin(v1.id)?.enabled, false)
        XCTAssertNil(f.store.library.plugin(v1.id)?.rollbackManifest)
        XCTAssertThrowsError(try f.apply(.rollback(v1.id)))
        try f.apply(.enable(v1.id, true))
        await f.fetch(try f.catalog(4, [v2]))
        XCTAssertNotNil(f.feed.failure)
        XCTAssertEqual(f.feed.catalog?.revision, 3)
    }

    func testWithdrawalAlsoRemovesRevokedRollbackButProtectsLocalWork() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let v1 = f.work(), v2 = f.work(1)
        try await f.publish(1, [v1])
        f.install(v1)
        try f.apply(.update(v2, origin: .imported))
        try await f.publish(2, [], revoked: [v1, v2])
        let installed = try XCTUnwrap(f.store.library.plugin(v2.id))
        XCTAssertEqual(installed.origin, .imported)
        XCTAssertTrue(installed.enabled)
        XCTAssertNil(installed.rollbackManifest)
        XCTAssertNil(installed.rollbackOrigin)
        let v3 = f.work(2)
        try await f.publish(3, [v3], revoked: [v1, v2])
        XCTAssertNil(f.feed.update(for: installed))
        f.session.previewSubscription(v3, library: f.store.library)
        XCTAssertNil(f.session.pendingImport)
        XCTAssertNotNil(f.session.errorMessage)
        XCTAssertThrowsError(try f.apply(.update(v3, origin: f.feed.origin)))
    }

    func testOfflineRestoreAndTamperedCacheNeverReplaceTrustOrInstall() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let first = try f.catalog(1, [f.work()])
        await f.fetch(first)
        f.install(f.work())
        let restarted = f.makeFeed()
        await restarted.restore(in: f.store)
        XCTAssertEqual(restarted.catalog, f.feed.catalog)
        XCTAssertNotNil(restarted.catalog)
        await f.fetch(nil, into: restarted)
        XCTAssertNotNil(restarted.failure)
        XCTAssertEqual(restarted.catalog?.revision, 1)
        let other = try CommunityFixture()
        defer { other.finish() }
        let disk = try XCTUnwrap(f.feed.activeCache)
        try disk.write(source: other.source, data: other.catalog(2, [other.work(2)]))
        let damaged = f.makeFeed()
        await damaged.restore(in: f.store)
        XCTAssertEqual(damaged.source, f.source)
        XCTAssertNil(damaged.catalog)
        XCTAssertNotNil(damaged.failure)
        await f.fetch(try f.catalog(1, [f.work(2)]), into: damaged)
        XCTAssertNil(damaged.catalog)
        await f.fetch(first, into: damaged)
        XCTAssertEqual(damaged.catalog?.revision, 1)
        XCTAssertEqual(f.store.library.installed.first?.manifest, f.work())
        try damaged.disconnect(in: f.store)
    }

    func testRejectOutOfOrderAndRewrittenVersionsAndStalePreview() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let work = f.work(1)
        try await f.publish(4, [work])
        let snapshot = try XCTUnwrap(f.feed.activeCache?.read()?.data)
        var changed = work
        changed.name = "同版本改名"
        for data in try [f.catalog(3, [work]), f.catalog(4, []), f.catalog(5, [changed]),
                         f.catalog(5, [f.work()]), Data("invalid".utf8)] {
            await f.fetch(data)
            XCTAssertNotNil(f.feed.failure)
            XCTAssertEqual(f.feed.catalog?.revision, 4)
            XCTAssertEqual(try f.feed.activeCache?.read()?.data, snapshot)
        }
        f.session.previewSubscription(work, library: f.store.library)
        try await f.publish(5, [f.work(2)])
        f.session.confirmImport(in: f.store)
        XCTAssertTrue(f.store.library.installed.isEmpty)
        XCTAssertNotNil(f.session.errorMessage)
        f.session.previewSubscription(f.work(2), library: f.store.library)
        try f.feed.disconnect(in: f.store)
        f.session.confirmImport(in: f.store)
        XCTAssertTrue(f.store.library.installed.isEmpty)
    }

    func testSearchAcrossFieldsSortAndSampleCollision() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        var countdown = f.work()
        f.session.loadSamplesIfNeeded()
        countdown.id = try XCTUnwrap(f.session.samples.first?.id)
        let clock = f.work(clock: true)
        try await f.publish(1, [countdown, clock])
        f.session.tab = .community
        func ids() -> [PanelPluginWorkID] { f.session.visibleEntries(library: f.store.library).map(\.id) }
        XCTAssertEqual(ids(), [clock.id, countdown.id])
        f.session.sortByUpdate = true
        XCTAssertEqual(ids(), [countdown.id, clock.id])
        f.session.query = " atlas  Project   productivity "
        XCTAssertEqual(ids(), [countdown.id])
        f.session.openDetail(countdown.id, in: f.store.library)
        XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.origin, f.feed.origin)
        XCTAssertEqual(f.session.detailEntry(library: f.store.library)?.manifest, countdown)
        f.session.category = .time
        XCTAssertTrue(ids().isEmpty)
    }

    func testMissingCacheAndDelistingStillProtectHistoryAcrossRestarts() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let v1 = f.work(), v2 = f.work(1)
        try await f.publish(1, [v2])
        try await f.publish(2, [])
        var changed = v2
        changed.name = "同版本修改"
        for work in [changed, v1] {
            await f.fetch(try f.catalog(3, [work]))
            XCTAssertEqual(f.feed.catalog?.revision, 2)
            XCTAssertNotNil(f.feed.failure)
        }
        try await f.publish(3, [], revoked: [v1])
        try XCTUnwrap(f.feed.activeCache).clear()
        let restarted = f.makeFeed()
        await restarted.restore(in: f.store)
        XCTAssertNil(restarted.catalog)
        await f.fetch(try f.catalog(4, [v2]), into: restarted)
        XCTAssertNil(restarted.catalog)
        XCTAssertNotNil(restarted.failure)
        await f.fetch(try f.catalog(4, [v2], revoked: [v1]), into: restarted)
        XCTAssertEqual(restarted.catalog?.revision, 4)
        try restarted.disconnect(in: f.store)
    }

    func testFailedReceiptWritesKeepPreviousOfflineCopyAndDoNotWithdraw() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        try await f.publish(1, [f.work()])
        f.install(f.work())
        let preferences = try XCTUnwrap(f.defaults as? CommunityTestDefaults)
        preferences.rejectChanges = true
        defer { preferences.rejectChanges = false }
        await f.fetch(try f.catalog(2, [], revoked: [f.work()]))
        XCTAssertNotNil(f.feed.failure)
        XCTAssertThrowsError(try f.feed.disconnect(in: f.store))
        let restarted = f.makeFeed()
        await restarted.restore(in: f.store)
        XCTAssertEqual(restarted.catalog?.revision, 1)
        XCTAssertTrue(try XCTUnwrap(f.store.library.plugin(f.work().id)).enabled)
    }

    func testWithdrawalDoesNotIncreaseSizeForEnabledUnpinnedWork() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        try await f.publish(1, [f.work()])
        f.install(f.work())
        let size = try JSONEncoder().encode(f.store.library).count
        try await f.publish(2, [], revoked: [f.work()])
        XCTAssertEqual(try JSONEncoder().encode(f.store.library).count, size)
        XCTAssertFalse(try XCTUnwrap(f.store.library.plugin(f.work().id)).enabled)
    }

    func testWithdrawalRemainsEffectiveAcrossRestartWhenOnlyLibraryWriteFailed() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let original = f.work(), update = f.work(1)
        try await f.publish(1, [original])
        f.install(original)
        try f.apply(.pin(original.id, true))
        let watcher = PanelPluginStore(defaults: f.defaults)
        let preferences = try XCTUnwrap(f.defaults as? CommunityTestDefaults)
        let before = preferences.data(forKey: PanelPluginStore.storageKey)
        preferences.rejectedKey = PanelPluginStore.storageKey
        await f.fetch(try f.catalog(2, [update], revoked: [original]))
        XCTAssertNotNil(f.feed.failure)
        XCTAssertEqual(preferences.data(forKey: PanelPluginStore.storageKey), before)
        XCTAssertThrowsError(try f.feed.disconnect(in: f.store))
        for store in [watcher, f.store, PanelPluginStore(defaults: preferences)] {
            store.reload()
            XCTAssertNil(store.library.pinnedID)
            XCTAssertEqual(store.library.plugin(original.id)?.withdrawn, true)
            XCTAssertThrowsError(try store.perform(.enable(original.id, true), expecting: store.library))
        }
        preferences.rejectedKey = nil
        try f.apply(.update(update, origin: .imported))
        XCTAssertThrowsError(try f.apply(.rollback(original.id)))
        try f.feed.disconnect(in: f.store)
        XCTAssertFalse(try XCTUnwrap(PanelPluginStore(defaults: preferences).library.plugin(update.id)).enabled)
    }

    func testCancelAfterWritingCacheLeavesOriginalSubscriptionUntouched() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        try await f.publish(1, [f.work()])
        f.install(f.work())
        let next = try f.catalog(2, [], revoked: [f.work()])
        let restarted = PluginCommunityFeed(defaults: f.defaults, cache: f.cache, fetch: { _ in next },
            writeCache: { cache, source, bytes in
                try cache.write(source: source, data: bytes)
                withUnsafeCurrentTask { $0?.cancel() }
            })
        await restarted.refresh(f.source, in: f.store)
        XCTAssertEqual(restarted.catalog?.revision, 1)
        let retained = f.makeFeed()
        await retained.restore(in: f.store)
        XCTAssertEqual(retained.catalog?.revision, 1)
        XCTAssertTrue(try XCTUnwrap(f.store.library.plugin(f.work().id)).enabled)
    }

    func testUnreadablePreferencesRequireExplicitDisconnectAndProtectNewerRecord() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let key = PluginCommunityFeed.storageKey
        f.defaults.set("invalid", forKey: key)
        let broken = f.makeFeed()
        await broken.restore(in: f.store)
        XCTAssertNotNil(broken.failure)
        XCTAssertTrue(broken.configured)
        try broken.disconnect(in: f.store)
        XCTAssertFalse(broken.configured)
        try await f.publish(1, [f.work()])
        XCTAssertThrowsError(try broken.disconnect(in: f.store))
        XCTAssertTrue(f.feed.configured)
    }

    func testCancelledSubscriptionLeavesNoDiskOrPreferences() async throws {
        let f = try CommunityFixture()
        defer { f.finish() }
        let bytes = try f.catalog(1, [f.work()])
        let feed = PluginCommunityFeed(defaults: f.defaults, cache: f.cache, fetch: { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return bytes
        })
        await feed.refresh(f.source, in: f.store)
        XCTAssertFalse(feed.configured)
        XCTAssertNil(feed.catalog)
        XCTAssertNil(try f.cache.read())
    }
}
