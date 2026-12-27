import AppKit
import Darwin
import XNookUpdateKit

// 只处理自身所在应用的更新。参数不包含任意源路径、目标路径或下载地址。
let args = CommandLine.arguments
let helper = URL(fileURLWithPath: args[0]).standardizedFileURL
let app = helper.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
if args.count == 3, args[1] == "--verify-release" {
    guard UpdateTransaction.versionParts(args[2]) != nil,
          (try? UpdatePackage.verify(app, version: args[2])) != nil else { exit(65) }
    exit(0)
}
guard args.count == 6, let token = UUID(uuidString: args[1]),
      let oldPID = pid_t(args[4]), oldPID > 1, oldPID == getppid() else { exit(64) }
let transaction = UpdateTransaction(application: app, installedVersion: args[2], targetVersion: args[3], id: token)
guard transaction.helper.path == helper.path else { exit(64) }

func showFailure(restored: Bool) {
    let zh = args[5] == "zh"
    let client = NSApplication.shared
    client.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = zh ? "X Nook 未能完成更新" : "X Nook could not complete the update"
    alert.informativeText = restored
        ? (zh ? "已恢复并重新打开原版本。" : "The previous version was restored and reopened.")
        : (zh ? "未能确认启动状态。旧版备份仍在，请先检查应用是否正在运行。"
              : "Startup could not be confirmed. Check whether X Nook is running before restoring the backup.")
    alert.addButton(withTitle: zh ? "好" : "OK")
    alert.addButton(withTitle: zh ? "查看备份" : "Show Backup")
    client.activate(ignoringOtherApps: true)
    if alert.runModal() == .alertSecondButtonReturn {
        NSWorkspace.shared.activateFileViewerSelecting([transaction.archive])
    }
}

let launcher = AppRelaunch(identifier: UpdatePackage.identifier)
do {
    if let outcome = try transaction.waitForExitAndActivate(parent: oldPID, runningPIDs: { launcher.runningPIDs },
                                                            launch: launcher.launch),
       outcome != .updated {
        showFailure(restored: outcome == .restored)
    }
} catch UpdateFailure.unsafeToReplace {
    exit(75)
} catch {
    exit(65)
}
