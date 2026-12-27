import XCTest
@testable import XNookUpdateKit

/// 可选实包验收。只在独立目录替换副本，启动结果由测试提供，不启动正式应用。
final class SignedUpdateTests: XCTestCase {
    func testStagingAndRollbackWithSignedRelease() throws {
        let env = ProcessInfo.processInfo.environment
        guard let original = env["XNOOK_TEST_PREVIOUS_APP"], let diskImage = env["XNOOK_TEST_UPDATE_DMG"],
              let hash = env["XNOOK_TEST_UPDATE_SHA256"], let target = env["XNOOK_TEST_UPDATE_VERSION"] else {
            throw XCTSkip("需要旧版应用、正式 DMG、SHA-256 和目标版本")
        }

        let fm = FileManager.default
        let source = URL(fileURLWithPath: original).resolvingSymlinksInPath()
        let image = URL(fileURLWithPath: diskImage).resolvingSymlinksInPath()
        let info = try Data(contentsOf: source.appendingPathComponent("Contents/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any]
        let version = try XCTUnwrap(plist?["CFBundleShortVersionString"] as? String)
        try UpdatePackage.verify(source, version: version)
        let directory = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("XNookUpdateTest-\(UUID().uuidString).noindex")
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        let app = directory.appendingPathComponent("X Nook.app")
        try fm.copyItem(at: source, to: app)

        for failToStart in [true, false] {
            let update = UpdateTransaction(application: app, installedVersion: version, targetVersion: target)
            let archive = directory.appendingPathComponent("\(update.id.uuidString).zip")
            try update.stageImage(image, hash: hash, archiveURL: archive) { _ in }
            try UpdatePackage.verify(app, version: version)
            try UpdatePackage.verify(update.candidate, version: target)
            let outcome = update.activate(validate: UpdatePackage.verify) { url in
                if failToStart, (try? UpdatePackage.verify(url, version: target)) != nil { return .failed }
                return .ready
            }
            XCTAssertEqual(outcome, failToStart ? .restored : .updated)
            try UpdatePackage.verify(app, version: failToStart ? version : target)
            XCTAssertTrue(fm.fileExists(atPath: archive.path))
            XCTAssertFalse(fm.fileExists(atPath: update.workspace.path))
        }
        // 只移除完整通过的隔离夹具。异常时保留现场。
        if testRun?.totalFailureCount == 0 { try fm.removeItem(at: directory) }
    }
}
