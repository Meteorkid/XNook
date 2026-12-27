import Darwin
import Foundation

public enum UpdateFailure: Error {
    case invalidVersion, invalidLocation, invalidSignature, damagedDownload, imageMount, imageDetach
    case staging, backup, helper, unsafeToReplace
}

public struct UpdateTransaction: Sendable {
    public let application: URL
    public let installedVersion: String
    public let targetVersion: String
    public let id: UUID

    public init(application: URL, installedVersion: String, targetVersion: String, id: UUID = UUID()) {
        self.application = application
        self.installedVersion = installedVersion
        self.targetVersion = targetVersion
        self.id = id
    }

    var workspace: URL {
        application.deletingLastPathComponent().appendingPathComponent(".xnook-update-\(id.uuidString).noindex")
    }
    var candidate: URL { workspace.appendingPathComponent("X Nook.app") }

    public enum Outcome: Equatable { case updated, restored, manualRecovery }
    public enum Launch: Equatable { case ready, failed, stillStarting }

    public var helper: URL { application.appendingPathComponent("Contents/MacOS/XNookUpdateHelper") }

    private var ownsWorkspace: Bool {
        var item = stat()
        return lstat(workspace.path, &item) == 0 && item.st_mode & S_IFMT == S_IFDIR
            && item.st_uid == getuid() && item.st_mode & 0o077 == 0
    }

    public static func versionParts(_ version: String) -> [Int]? {
        guard version.utf8.count <= 41 else { return nil }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part -> Int? in
            guard let value = Int(part), value >= 0, String(value) == part else { return nil }
            return value
        }
        return parts.count == 3 && numbers.count == 3 ? numbers : nil
    }

    public func validateVersions() throws {
        guard let old = Self.versionParts(installedVersion),
              let new = Self.versionParts(targetVersion), old.lexicographicallyPrecedes(new) else {
            throw UpdateFailure.invalidVersion
        }
    }

    /// 握手前取得与开发安装器共用的排他锁，直至启动或回退完成。
    func withInstallationLock<T>(_ work: () throws -> T) throws -> T {
        let lock = application.deletingLastPathComponent().appendingPathComponent(".X Nook.app.install.lock")
        let fd = open(lock.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw UpdateFailure.unsafeToReplace }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw UpdateFailure.unsafeToReplace }
        return try work()
    }

    private var ready: URL { workspace.appendingPathComponent("ready") }
    private var approved: URL { workspace.appendingPathComponent("approved") }

    public var helperIsReady: Bool {
        guard ownsWorkspace, let bytes = try? Data(contentsOf: ready),
              let pid = pid_t(String(decoding: bytes, as: UTF8.self)), pid > 1 else { return false }
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path ==
            helper.resolvingSymlinksInPath().path
    }

    public func approveExit() throws {
        guard helperIsReady, rename(ready.path, approved.path) == 0 else { throw UpdateFailure.helper }
    }

    /// 父进程退出时，Launch Services 仍可能短暂列出它。仅等待这个旧 PID，
    /// 其他实例一旦出现立即让位，不能替换用户刚刚重新打开的应用。
    static func waitForPreviousExit(_ parent: pid_t, timeout: TimeInterval = 5,
                                    runningPIDs: () -> [pid_t]) -> Bool {
        guard parent > 1 else { return false }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        repeat {
            let listed = runningPIDs()
            guard listed.allSatisfy({ $0 == parent }) else { return false }
            if listed.isEmpty, kill(parent, 0) != 0, errno == ESRCH { return true }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.025))
        } while true
    }

    public func waitForExitAndActivate(parent: pid_t, runningPIDs: () -> [pid_t],
                                       launch: (URL) -> Launch) throws -> Outcome? {
        try validateVersions()
        try validateLocation()
        guard ownsWorkspace, getppid() == parent else { throw UpdateFailure.unsafeToReplace }
        return try withInstallationLock {
            try UpdatePackage.verify(application, version: installedVersion)
            try UpdatePackage.verify(candidate, version: targetVersion)
            try Self.run("/usr/bin/unzip", ["-tq", archive.path], failure: .backup)
            guard getppid() == parent else { return nil }
            try Data(String(getpid()).utf8).write(to: ready, options: .withoutOverwriting)
            let timeout = ProcessInfo.processInfo.systemUptime + 60
            while getppid() == parent {
                guard ownsWorkspace else { return nil }
                if !FileManager.default.fileExists(atPath: ready.path),
                   !FileManager.default.fileExists(atPath: approved.path) { return nil }
                // 只让未确认的握手超时。rename 成功后必须等旧进程真正退出。
                if ProcessInfo.processInfo.systemUptime >= timeout, unlink(ready.path) == 0 { return nil }
                Thread.sleep(forTimeInterval: 0.10)
            }
            guard ownsWorkspace, unlink(approved.path) == 0 else { return nil }
            guard Self.waitForPreviousExit(parent, runningPIDs: runningPIDs) else { return .manualRecovery }
            return activate(validate: UpdatePackage.verify, isRunning: { !runningPIDs().isEmpty }, launch: launch)
        }
    }

    /// 交换目录后旧包保留在原暂存位，启动成功才清理。
    func activate(validate: (URL, String) throws -> Void, isRunning: () -> Bool = { false },
                  launch: (URL) -> Launch) -> Outcome {
        guard !isRunning() else { return .manualRecovery }
        var swapped = false
        do {
            try validateVersions()
            try validate(application, installedVersion)
            try validate(candidate, targetVersion)
            guard !isRunning() else { return .manualRecovery }
            try swap()
            swapped = true
            try validate(application, targetVersion)
            switch launch(application) {
            case .ready:
                discardCandidate()
                return .updated
            case .stillStarting:
                // 启动慢的进程仍可能持有用户数据，不能在其脚下换包。
                return .manualRecovery
            case .failed:
                break
            }
        } catch {
            // 失败后先复核旧包，下面只会启动原版本。
        }

        do {
            guard !isRunning() else { return .manualRecovery }
            if swapped {
                try validate(candidate, installedVersion)
                guard !isRunning() else { return .manualRecovery }
                try swap()
            }
            try validate(application, installedVersion)
            guard launch(application) == .ready else { return .manualRecovery }
            discardCandidate()
            return .restored
        } catch {
            return .manualRecovery
        }
    }

    private func swap() throws {
        guard renamex_np(application.path, candidate.path, UInt32(RENAME_SWAP)) == 0 else {
            throw UpdateFailure.unsafeToReplace
        }
    }

    public func discardCandidate() {
        guard ownsWorkspace else { return }
        unlink(ready.path)
        try? FileManager.default.removeItem(at: candidate)
        // 只删空目录。未知文件和异常现场一律保留。
        rmdir(workspace.path)
    }
}
