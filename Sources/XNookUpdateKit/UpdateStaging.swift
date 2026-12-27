import Darwin
import Foundation

extension UpdateTransaction {
    public enum Stage: Sendable { case checkingImage, staging, backingUp }

    public static var backups: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("XNook Backups/Updates", isDirectory: true)
    }

    public var archive: URL {
        Self.backups.appendingPathComponent("XNook-\(installedVersion)-\(id.uuidString).zip")
    }

    public func validateLocation() throws {
        let folders = [URL(fileURLWithPath: "/Applications", isDirectory: true),
                       FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        guard application.isFileURL, application.lastPathComponent == "X Nook.app",
              application.standardizedFileURL.path == application.resolvingSymlinksInPath().path,
              folders.contains(where: { $0.appendingPathComponent("X Nook.app").path == application.path }),
              FileManager.default.isWritableFile(atPath: application.deletingLastPathComponent().path) else {
            throw UpdateFailure.invalidLocation
        }
    }

    /// 校验、复制、卸载和备份全部成功后，主应用才可请求退出。
    public func prepare(image: URL, hash: String, onStage: (Stage) -> Void) throws {
        try validateLocation()
        try stageImage(image, hash: hash, archiveURL: archive, onStage: onStage)
    }

    func stageImage(_ image: URL, hash: String, archiveURL: URL, onStage: (Stage) -> Void) throws {
        try validateVersions()
        onStage(.checkingImage)
        try UpdatePackage.checkImage(image, expectedHash: hash)
        try UpdatePackage.verify(application, version: installedVersion)
        try Task.checkCancellation()
        onStage(.staging)
        guard mkdir(workspace.path, 0o700) == 0 else { throw UpdateFailure.staging }
        do {
            try Self.withReadOnlyImage(image) { source in
                try UpdatePackage.verify(source, version: targetVersion)
                try Task.checkCancellation()
                try Self.run("/usr/bin/ditto", [source.path, candidate.path], failure: .staging)
                try UpdatePackage.verify(candidate, version: targetVersion)
            }
            try Task.checkCancellation()
            onStage(.backingUp)
            try makeBackup(at: archiveURL)
        } catch {
            discardCandidate()
            throw error
        }
    }

    func makeBackup(at destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        guard !fm.fileExists(atPath: destination.path) else { throw UpdateFailure.backup }
        let partial = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: partial) }
        try Self.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", application.path, partial.path],
                     failure: .backup)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: partial.path)
        try Self.run("/usr/bin/unzip", ["-tq", partial.path], failure: .backup)
        try fm.moveItem(at: partial, to: destination)
    }

    private static func withReadOnlyImage(_ image: URL, copy: (URL) throws -> Void) throws {
        // 挂载点与可清理的暂存目录分离。卸载失败时绝不递归删除挂载点。
        let mount = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("XNook-volume-\(UUID().uuidString).noindex")
        guard mkdir(mount.path, 0o700) == 0 else { throw UpdateFailure.imageMount }
        defer { rmdir(mount.path) }
        try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen",
                                    "-mountpoint", mount.path, image.path], failure: .imageMount)
        let result = Result { try copy(mount.appendingPathComponent("X Nook.app")) }
        try run("/usr/bin/hdiutil", ["detach", mount.path], failure: .imageDetach)
        try result.get()
    }

    static func run(_ executable: String, _ arguments: [String], failure: UpdateFailure) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { throw failure }
        guard finished.wait(timeout: .now() + 120) == .success else {
            if process.isRunning { process.terminate() }
            throw failure
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw failure }
    }
}
