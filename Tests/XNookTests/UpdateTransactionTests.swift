import XCTest
@testable import XNookUpdateKit
@testable import XNook

final class UpdateTransactionTests: XCTestCase {
    private var directory: URL!
    private var update: UpdateTransaction!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".noindex")
        update = UpdateTransaction(application: directory.appendingPathComponent("X Nook.app"),
                                   installedVersion: "2.0.0", targetVersion: "2.0.1", id: UUID())
        for (url, version) in [(update.application, "2.0.0"), (update.candidate, "2.0.1")] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try version.write(to: url.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        }
    }

    override func tearDownWithError() throws {
        if let directory { try FileManager.default.removeItem(at: directory) }
    }

    private func version(_ url: URL) throws -> String {
        try String(contentsOf: url.appendingPathComponent("version"), encoding: .utf8)
    }

    private func validate(_ url: URL, _ expected: String) throws {
        guard try version(url) == expected else { throw CocoaError(.fileReadCorruptFile) }
    }

    func testFailedLaunchRestoresOriginalBundleAndRelaunchesIt() throws {
        var attempted = [String]()
        let result = update.activate(validate: validate) { url in
            attempted.append((try? self.version(url)) ?? "missing")
            return attempted.count == 1 ? .failed : .ready
        }
        XCTAssertEqual(result, .restored)
        XCTAssertEqual(attempted, ["2.0.1", "2.0.0"])
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testSuccessfulStartKeepsNewBundleAndDropsStagingCopy() throws {
        let outcome = update.activate(validate: validate) { _ in .ready }
        XCTAssertEqual(outcome, .updated)
        XCTAssertEqual(try version(update.application), "2.0.1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: update.workspace.path))
    }

    func testHandoffWaitsForTerminatedParentToDisappearFromLaunchServices() {
        let predecessor = pid_t.max
        var replies: [[pid_t]] = [[predecessor], [predecessor], []]
        let ready = UpdateTransaction.waitForPreviousExit(predecessor, timeout: 1) {
            replies.isEmpty ? [] : replies.removeFirst()
        }
        XCTAssertTrue(ready)
        XCTAssertTrue(replies.isEmpty)
        XCTAssertFalse(UpdateTransaction.waitForPreviousExit(predecessor, timeout: 0) { [predecessor] })
        XCTAssertFalse(UpdateTransaction.waitForPreviousExit(predecessor) { [predecessor, getpid()] })
        XCTAssertFalse(UpdateTransaction.waitForPreviousExit(predecessor) { [getpid()] })
        XCTAssertFalse(UpdateTransaction.waitForPreviousExit(getpid(), timeout: 0) { [] })
    }

    func testNoReplacementWhileAnApplicationStillOwnsThePath() throws {
        XCTAssertEqual(update.activate(validate: validate, isRunning: { true }) { _ in
            XCTFail("No duplicate launch")
            return .failed
        }, .manualRecovery)
        XCTAssertEqual(try version(update.application), "2.0.0")
        XCTAssertEqual(try version(update.candidate), "2.0.1")
    }

    func testSecondInstallerCannotGetReadyBeforeLockIsReleased() throws {
        try update.withInstallationLock {
            XCTAssertThrowsError(try update.withInstallationLock { XCTFail("Concurrent installer entered") }) {
                XCTAssertEqual($0 as? UpdateFailure, .unsafeToReplace)
            }
            XCTAssertFalse(update.helperIsReady)
            XCTAssertThrowsError(try update.approveExit())
        }
        XCTAssertNoThrow(try update.withInstallationLock {})
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testChildThatExitsBeforeReadyCannotCloseParent() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/false")
        try child.run()
        do {
            try await UpdateInstaller.waitForReady(child, transaction: update)
            XCTFail("Process creation alone must not be enough")
        } catch {
            XCTAssertEqual(error as? UpdateFailure, .helper)
        }
        XCTAssertThrowsError(try update.approveExit())
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testReadySignalRequiresExpectedHelperProcessAndCanBeConsumedOnce() async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: update.helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: update.helper)
        let marker = update.workspace.appendingPathComponent("ready")
        try Data(String(getpid()).utf8).write(to: marker)
        XCTAssertFalse(update.helperIsReady)
        let child = Process()
        child.executableURL = update.helper
        child.arguments = ["8"]
        try child.run()
        defer { if child.isRunning { child.terminate() }; child.waitUntilExit() }
        try Data(String(child.processIdentifier).utf8).write(to: marker)
        try await UpdateInstaller.waitForReady(child, transaction: update)
        try update.approveExit()
        XCTAssertFalse(update.helperIsReady)
        XCTAssertThrowsError(try update.approveExit())
        XCTAssertTrue(fm.fileExists(atPath: update.workspace.appendingPathComponent("approved").path))
    }

    func testRestartWhileVerifyingOldBundleCancelsRollbackSwap() throws {
        var reopened = false
        let outcome = update.activate(validate: { url, version in
            try self.validate(url, version)
            if url == self.update.candidate && version == "2.0.0" { reopened = true }
        }, isRunning: { reopened }) { _ in .failed }
        XCTAssertEqual(outcome, .manualRecovery)
        XCTAssertEqual(try version(update.application), "2.0.1")
        XCTAssertEqual(try version(update.candidate), "2.0.0")
    }

    func testUnconfirmedStartupPreservesBothCopiesWithoutReplacingRunningProcess() throws {
        XCTAssertEqual(update.activate(validate: validate) { _ in .stillStarting }, .manualRecovery)
        XCTAssertEqual(try version(update.application), "2.0.1")
        XCTAssertEqual(try version(update.candidate), "2.0.0")
    }

    func testTamperedStagedBundleNeverStarts() throws {
        try "changed".write(to: update.candidate.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        let result = update.activate(validate: validate) { url in
            XCTAssertEqual(try? self.version(url), "2.0.0")
            return .ready
        }
        XCTAssertEqual(result, .restored)
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testVerificationRefusesRollbackAndNonReleaseVersion() {
        for target in ["2.0.0", "1.9.8", "../", "2.1.0-beta", "2.0.1/other", "02.0.1"] {
            let plan = UpdateTransaction(application: update.application, installedVersion: "2.0.0", targetVersion: target)
            XCTAssertThrowsError(try plan.validateVersions())
        }
        XCTAssertNoThrow(try update.validateVersions())
    }

    func testDamagedDownloadStopsBeforeMountAndCannotReplaceInstalledApp() throws {
        let file = directory.appendingPathComponent("download.dmg")
        try Data("not a disk image".utf8).write(to: file)
        XCTAssertThrowsError(try UpdatePackage.checkImage(file, expectedHash: String(repeating: "0", count: 64))) {
            XCTAssertEqual($0 as? UpdateFailure, .damagedDownload)
        }
        XCTAssertThrowsError(try UpdatePackage.verify(update.candidate, version: "2.0.1"))
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testBackupContainsOriginalBundleAndCanBeRestoredSeparately() throws {
        let backup = directory.appendingPathComponent("backup.zip")
        try update.makeBackup(at: backup)
        let restored = directory.appendingPathComponent("restored")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", backup.path, restored.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(try version(restored.appendingPathComponent("X Nook.app")), "2.0.0")
        XCTAssertThrowsError(try update.makeBackup(at: backup))
    }

    func testPostSwapValidationFailureRestoresWithoutEverOpeningNewVersion() throws {
        var attempted = [String]()
        let result = update.activate(validate: { url, expected in
            if url == self.update.application && expected == "2.0.1" { throw UpdateFailure.invalidSignature }
            try self.validate(url, expected)
        }) { url in
            attempted.append((try? self.version(url)) ?? "missing")
            return .ready
        }
        XCTAssertEqual(result, .restored)
        XCTAssertEqual(attempted, ["2.0.0"])
        XCTAssertEqual(try version(update.application), "2.0.0")
    }

    func testChangingSourceOrUnverifiedDestinationStopsUpdate() throws {
        XCTAssertThrowsError(try update.validateLocation())
        try "different".write(to: update.application.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        XCTAssertEqual(update.activate(validate: validate) { _ in
            XCTFail("Unexpected app must not launch")
            return .failed
        }, .manualRecovery)
        XCTAssertEqual(try version(update.application), "different")
        XCTAssertEqual(try version(update.candidate), "2.0.1")
    }
}
