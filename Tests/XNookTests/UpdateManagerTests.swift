import XCTest
import XNookUpdateKit
@testable import XNook

@MainActor
final class UpdateManagerTests: XCTestCase {
    func testCancellingAnUpdateNeverRequestsExitAndAllowsRetry() async throws {
        let manager = UpdateManager(currentVersion: "2.0.0")
        let release = try XCTUnwrap(OfficialReleases(tag: "v2.0.1"))
        manager.applyCheckResult(.init(tagName: release.tag, htmlURL: release.page, publishedAt: nil, assets: [], body: nil))
        let started = expectation(description: "download started")
        let attempt = Task {
            await manager.installUpdate(prepare: { _, _, _ in
                started.fulfill()
                try await Task.sleep(for: .seconds(5))
                throw UpdateFailure.staging
            }, requestExit: { XCTFail("Cancel must keep the old app open") })
        }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(manager.canCancelUpdate)
        manager.cancelUpdate()
        await attempt.value
        XCTAssertFalse(manager.canCancelUpdate)
        XCTAssertEqual(manager.state, .updateAvailable(version: "2.0.1"))
    }

    func testOnlyNewerOfficialReleaseCanRequestExitAndOnlyOnce() async throws {
        let manager = UpdateManager(currentVersion: "2.0.0")
        let release = try XCTUnwrap(OfficialReleases(tag: "v2.0.1"))
        var prepares = 0
        var exits = 0
        let prepare: UpdateInstaller.Prepare = { remote, installed, _ in
            prepares += 1
            XCTAssertEqual(remote, release)
            XCTAssertEqual(installed, "2.0.0")
            return UpdateTransaction(application: FileManager.default.temporaryDirectory.appendingPathComponent("X Nook.app"),
                                     installedVersion: installed, targetVersion: remote.version)
        }
        for (tag, page) in [("v2.0.0", "https://github.com/Meteorkid/XNook/releases/tag/v2.0.0"),
                            ("v1.6.8", "https://github.com/Meteorkid/XNook/releases/tag/v1.6.8"),
                            (release.tag, "https://example.org/\(release.tag)")] {
            manager.applyCheckResult(.init(tagName: tag, htmlURL: URL(string: page)!, publishedAt: nil, assets: [], body: nil))
            XCTAssertNil(manager.availableUpdate)
            await manager.installUpdate(prepare: prepare, requestExit: { exits += 1 })
        }
        XCTAssertEqual(prepares, 0)
        manager.applyCheckResult(.init(tagName: release.tag, htmlURL: release.page, publishedAt: nil, assets: [], body: nil))
        for _ in 0..<2 { await manager.installUpdate(prepare: prepare, requestExit: { exits += 1 }) }
        XCTAssertEqual(prepares, 1)
        XCTAssertEqual(exits, 1)
        XCTAssertEqual(manager.finishUpdateBeforeQuit(notesSaved: true) { plan in
            XCTAssertEqual(plan.targetVersion, "2.0.1")
        }, true)
    }

    func testPreparationOrHelperFailureKeepsCurrentProcessAndAllowsRetry() async throws {
        let manager = UpdateManager(currentVersion: "2.0.0")
        let release = try XCTUnwrap(OfficialReleases(tag: "v2.0.1"))
        manager.applyCheckResult(.init(tagName: release.tag, htmlURL: release.page, publishedAt: nil, assets: [], body: nil))
        await manager.installUpdate(prepare: { _, _, _ in throw UpdateFailure.backup },
                                    requestExit: { XCTFail("A failed backup must not request termination") })
        guard case .failed = manager.state else { return XCTFail("Backup failure must be visible") }
        XCTAssertEqual(manager.availableUpdate, release)
        await manager.installUpdate(prepare: { remote, installed, _ in
            UpdateTransaction(application: FileManager.default.temporaryDirectory.appendingPathComponent("X Nook.app"),
                              installedVersion: installed, targetVersion: remote.version)
        }, requestExit: {})
        XCTAssertEqual(manager.finishUpdateBeforeQuit(notesSaved: true) { _ in throw UpdateFailure.helper }, false)
        XCTAssertFalse(manager.isBusy)
        XCTAssertEqual(manager.availableUpdate, release)
    }

    func testOfflineAndRateLimitErrorsOfferManualReleasePage() async {
        for error: Error in [URLError(.notConnectedToInternet), URLError(.timedOut), OfficialReleases.Failure.rateLimited] {
            let manager = UpdateManager(fetchReleaseData: { throw error })
            await manager.checkForUpdates()
            guard case let .failed(message) = manager.state else { return XCTFail("No actionable error") }
            XCTAssertNotEqual(message, L10n.updateCheckFailed)
            XCTAssertNil(manager.availableUpdate)
            XCTAssertEqual(manager.releasePage, OfficialReleases.latestPage)
        }
    }

    func testPreparedUpdateIsCancelledWhenNotesCannotBeSaved() async throws {
        let manager = UpdateManager()
        let release = try XCTUnwrap(OfficialReleases(tag: "v99.0.1"))
        manager.applyCheckResult(.init(tagName: release.tag, htmlURL: release.page,
                                       publishedAt: nil, assets: [], body: nil))
        var exitRequested = false
        await manager.installUpdate(prepare: { remote, installed, _ in
            UpdateTransaction(application: FileManager.default.temporaryDirectory.appendingPathComponent("X Nook.app"),
                              installedVersion: installed, targetVersion: remote.version)
        }, requestExit: { exitRequested = true })
        XCTAssertTrue(exitRequested)
        XCTAssertTrue(manager.isBusy)
        let shouldExit = manager.finishUpdateBeforeQuit(notesSaved: false) { _ in
            XCTFail("Saving failed. No installation helper may run.")
        }
        XCTAssertEqual(shouldExit, false)
        XCTAssertFalse(manager.isBusy)
        XCTAssertNil(manager.finishUpdateBeforeQuit(notesSaved: true))
        XCTAssertEqual(manager.latestRelease?.tagName, "v99.0.1")
    }

    func testMenuAndAutomaticCheckCannotLaunchDuplicateRequests() async {
        var calls = 0
        var firstRequest: CheckedContinuation<Void, Never>?
        let manager = UpdateManager(fetchReleaseData: {
            calls += 1
            if calls == 1 { await withCheckedContinuation { firstRequest = $0 } }
            return Data(#"{"tag_name":"v2.0.0","html_url":"https://github.com/Meteorkid/XNook/releases/tag/v2.0.0","published_at":"2026-12-27T00:00:00Z","assets":[]}"#.utf8)
        })
        let first = Task { await manager.checkForUpdates() }
        while firstRequest == nil { await Task.yield() }
        await manager.checkForUpdates()
        firstRequest?.resume()
        await first.value
        XCTAssertEqual(calls, 1)
    }

    func testParsesGitHubReleasePayload() throws {
        let data = #"{"tag_name":"v1.2.6","html_url":"https://example.com/release","published_at":"2026-04-14T12:00:00Z","assets":[]}"#.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)

        XCTAssertEqual(release.tagName, "v1.2.6")
        XCTAssertEqual(release.htmlURL, URL(string: "https://example.com/release"))
        XCTAssertEqual(release.normalizedVersion, "1.2.6")
    }

    func testApplyCheckResultTransitionsToUpdateAvailable() throws {
        let manager = UpdateManager()
        let currentVersion = manager.currentVersion
        let remoteVersion = bumpedPatchVersion(from: currentVersion)
        let data = #"{"tag_name":"\#(remoteVersion)","html_url":"https://example.com/release","published_at":"2026-04-14T12:00:00Z","assets":[]}"#.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)

        manager.applyCheckResult(release)

        XCTAssertEqual(manager.latestRelease?.tagName, remoteVersion)
        XCTAssertEqual(manager.state, .updateAvailable(version: UpdateManager.normalize(version: remoteVersion)))
        XCTAssertNotNil(manager.lastCheckedAt)
    }

    func testApplyCheckResultTransitionsToUpToDateForCurrentVersion() throws {
        let manager = UpdateManager()
        let data = #"{"tag_name":"v\#(manager.currentVersion)","html_url":"https://example.com/release","published_at":"2026-04-14T12:00:00Z","assets":[]}"#.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)

        manager.applyCheckResult(release)

        XCTAssertEqual(manager.state, .upToDate)
        XCTAssertEqual(manager.latestRelease?.normalizedVersion, manager.currentVersion)
    }

    func testCheckForUpdatesClearsStaleReleaseOnDecodeFailure() async throws {
        let manager = UpdateManager(fetchReleaseData: {
            Data("not valid json".utf8)
        })
        let staleData = #"{"tag_name":"v9.9.9","html_url":"https://example.com/release","published_at":"2026-04-14T12:00:00Z","assets":[]}"#.data(using: .utf8)!
        manager.latestRelease = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: staleData)

        await manager.checkForUpdates()

        XCTAssertNil(manager.latestRelease)
        XCTAssertEqual(manager.state, .failed(message: L10n.updateCheckFailed))
        XCTAssertNotNil(manager.lastCheckedAt)
    }

    // MARK: - normalize

    func testNormalizeStripsVPrefix() {
        XCTAssertEqual(UpdateManager.normalize(version: "v1.2.3"), "1.2.3")
    }

    func testNormalizeStripsCapitalVPrefix() {
        XCTAssertEqual(UpdateManager.normalize(version: "V1.2.3"), "1.2.3")
    }

    func testNormalizeTrimsWhitespace() {
        XCTAssertEqual(UpdateManager.normalize(version: " v1.2.3 "), "1.2.3")
    }

    func testNormalizeNoPrefix() {
        XCTAssertEqual(UpdateManager.normalize(version: "1.2.3"), "1.2.3")
    }

    // MARK: - isRemoteVersionNewer

    func testRemoteNewerPatch() {
        XCTAssertTrue(UpdateManager.isRemoteVersionNewer("1.2.4", than: "1.2.3"))
    }

    func testRemoteOlder() {
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.2.3", than: "1.2.4"))
    }

    func testRemoteEqual() {
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.2.3", than: "1.2.3"))
    }

    func testRemoteNewerMajor() {
        XCTAssertTrue(UpdateManager.isRemoteVersionNewer("2.0.0", than: "1.9.9"))
    }

    func testMajorReleaseAfter168SelectsMacInstallerAlongsideChecksum() throws {
        let data = Data("""
        {"tag_name":"v2.0.0","html_url":"https://github.com/Meteorkid/XNook/releases/tag/v2.0.0",
         "published_at":"2026-12-27T00:00:00Z","assets":[
           {"name":"SHA256SUMS-2.0.0.txt","browser_download_url":"https://example.com/SHA256SUMS-2.0.0.txt"},
           {"name":"XNook-2.0.0.dmg","browser_download_url":"https://example.com/XNook-2.0.0.dmg"}]}
        """.utf8)
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)
        XCTAssertEqual(release.normalizedVersion, "2.0.0")
        XCTAssertTrue(UpdateManager.isRemoteVersionNewer(release.normalizedVersion, than: "1.6.8"))
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.6.8", than: release.normalizedVersion))
        XCTAssertEqual(release.dmgURL?.lastPathComponent, "XNook-2.0.0.dmg")
    }

    func testRemoteNewerMinor() {
        XCTAssertTrue(UpdateManager.isRemoteVersionNewer("1.3.0", than: "1.2.9"))
    }

    func testRemoteShorterVersionTreatedAsOlder() {
        // "1.2" should be treated as "1.2.0", which is older than "1.2.3"
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.2", than: "1.2.3"))
    }

    func testRemoteLongerVersionTreatedAsNewer() {
        // "1.2.3.1" should be newer than "1.2.3"
        XCTAssertTrue(UpdateManager.isRemoteVersionNewer("1.2.3.1", than: "1.2.3"))
    }

    func testInvalidVersionReturnsFalse() {
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("abc", than: "1.2.3"))
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.2.3", than: "xyz"))
    }

    func testEmptyVersionReturnsFalse() {
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("", than: "1.2.3"))
        XCTAssertFalse(UpdateManager.isRemoteVersionNewer("1.2.3", than: ""))
    }

    // MARK: - applyCheckResult with older remote

    func testApplyCheckResultWithOlderRemoteSetsUpToDate() throws {
        let manager = UpdateManager()
        let data = #"{"tag_name":"v0.0.1","html_url":"https://example.com/release","published_at":"2026-04-14T12:00:00Z","assets":[]}"#.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)

        manager.applyCheckResult(release)

        XCTAssertEqual(manager.state, .upToDate)
    }

    // MARK: - ReleaseInfo.dmgURL

    func testDmgURLPicksFirstDmgAsset() throws {
        let data = """
        {"tag_name":"v1.0.0","html_url":"https://example.com","published_at":"2026-04-14T12:00:00Z",
         "assets":[{"name":"not-a-dmg.zip","browser_download_url":"https://example.com/zip"},
                   {"name":"1.0.0.dmg","browser_download_url":"https://example.com/dmg"}]}
        """.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)
        XCTAssertEqual(release.dmgURL, URL(string: "https://example.com/dmg"))
    }

    func testDmgURLReturnsNilWhenNoDmg() throws {
        let data = """
        {"tag_name":"v1.0.0","html_url":"https://example.com","published_at":"2026-04-14T12:00:00Z",
         "assets":[{"name":"not-a-dmg.zip","browser_download_url":"https://example.com/zip"}]}
        """.data(using: .utf8)!
        let release = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)
        XCTAssertNil(release.dmgURL)
    }

    @MainActor
    func testUnifiedUpdateToggleDefaults() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "autoCheckForUpdates")
        defaults.removeObject(forKey: "autoDownloadUpdates")
        defaults.removeObject(forKey: "autoInstallUpdates")
        let manager = UpdateManager(currentVersion: "2.0.2")
        XCTAssertTrue(manager.autoCheckForUpdates)
        XCTAssertTrue(manager.autoDownloadUpdates)
        XCTAssertFalse(manager.autoInstallUpdates)
    }

    @MainActor
    func testPrepareInBackgroundReusesTransactionAndHonorsIdleGate() async {
        let manager = UpdateManager(currentVersion: "2.0.2")
        manager.autoDownloadUpdates = true
        manager.autoInstallUpdates = true
        var idle = false
        manager.isIdleForAutoInstall = { idle }

        let targetVersion = "2.1.0"
        manager.applyCheckResult(.init(
            tagName: "v\(targetVersion)",
            htmlURL: URL(string: "https://github.com/Meteorkid/XNook/releases/tag/v\(targetVersion)")!,
            publishedAt: Date(),
            assets: [],
            body: nil
        ))

        let fakeApp = URL(fileURLWithPath: "/Applications/X Nook.app")
        var prepareCalls = 0
        var exitCalls = 0
        let prepare: UpdateInstaller.Prepare = { release, installed, _ in
            prepareCalls += 1
            return UpdateTransaction(application: fakeApp, installedVersion: installed, targetVersion: release.version)
        }

        await manager.prepareUpdateInBackground(prepare: prepare, requestExit: { exitCalls += 1 })
        XCTAssertEqual(prepareCalls, 1)
        XCTAssertEqual(manager.state, .readyToInstall(version: targetVersion))
        XCTAssertEqual(exitCalls, 0, "非空闲时不应触发自动安装重启")

        idle = true
        XCTAssertTrue(manager.attemptAutoInstallIfIdle(requestExit: { exitCalls += 1 }))
        XCTAssertEqual(prepareCalls, 1, "空闲自动安装应复用已准备事务")
        XCTAssertEqual(exitCalls, 1)

        // 若手动触发未就绪，清理后状态恢复正常。
        manager.discardPreparedUpdate()
    }

    private func bumpedPatchVersion(from version: String) -> String {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return "v1.0.1" }

        var bumped = parts
        bumped[bumped.count - 1] += 1
        return "v" + bumped.map(String.init).joined(separator: ".")
    }
}
