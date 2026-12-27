import AppKit
import Darwin
import XNookUpdateKit

/// 等待启动完成并稳定运行，区分启动失败和仍在启动的应用。
struct AppRelaunch {
    let identifier: String
    var runningPIDs: [pid_t] { runningApps().map(\.processIdentifier) }

    private func runningApps() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { !$0.isTerminated && $0.processIdentifier != getpid() }
    }

    // 启动服务会使用 /tmp 等别名，也可能在旧应用被移走后仍报告原来的注册路径。
    private func isExpectedProcess(_ app: NSRunningApplication, at url: URL) -> Bool {
        guard app.bundleURL?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path,
              let executable = app.executableURL?.resolvingSymlinksInPath() else { return false }
        var path = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(app.processIdentifier, &path, UInt32(path.count)) > 0 else { return false }
        return URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath().path == executable.path
    }

    func launch(_ url: URL) -> UpdateTransaction.Launch {
        guard runningApps().isEmpty else { return .stillStarting }
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = ["-g", url.path]
        do { try opener.run() } catch { return .failed }

        let started = ProcessInfo.processInfo.systemUptime
        var seen: NSRunningApplication?
        var readySince: TimeInterval?
        while ProcessInfo.processInfo.systemUptime - started < 45 {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            if let current = runningApps().first {
                if current.processIdentifier != seen?.processIdentifier { readySince = nil }
                seen = current
                if current.isFinishedLaunching {
                    guard isExpectedProcess(current, at: url) else { return .stillStarting }
                    let now = ProcessInfo.processInfo.systemUptime
                    if let readySince, now - readySince >= 2 { return .ready }
                    if readySince == nil { readySince = now }
                }
            } else if seen?.isTerminated == true || (!opener.isRunning && opener.terminationStatus != 0) {
                return .failed
            }
        }
        return runningApps().isEmpty && !opener.isRunning ? .failed : .stillStarting
    }
}
