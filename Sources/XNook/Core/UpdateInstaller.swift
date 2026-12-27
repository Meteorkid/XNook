import Foundation
import XNookUpdateKit

enum UpdateInstaller {
    enum Stage: Sendable {
        case checksum, download, verification, staging, backup, restart

        var title: String {
            switch self {
            case .checksum: return L10n.localized(zh: "正在获取校验文件", en: "Fetching checksum")
            case .download: return L10n.localized(zh: "正在下载新版", en: "Downloading update")
            case .verification: return L10n.localized(zh: "正在校验安装包", en: "Verifying download")
            case .staging: return L10n.localized(zh: "正在验证应用签名", en: "Checking signature")
            case .backup: return L10n.localized(zh: "正在备份旧版", en: "Backing up current version")
            case .restart: return L10n.localized(zh: "准备重新启动", en: "Preparing to restart")
            }
        }
    }

    typealias Progress = @Sendable (Stage) -> Void
    typealias Prepare = (OfficialReleases, String, @escaping Progress) async throws -> UpdateTransaction

    static func prepare(_ release: OfficialReleases, installed: String, progress: @escaping Progress) async throws -> UpdateTransaction {
        let transaction = UpdateTransaction(application: Bundle.main.bundleURL, installedVersion: installed,
                                            targetVersion: release.version)
        try transaction.validateVersions()
        try transaction.validateLocation()
        guard FileManager.default.isExecutableFile(atPath: transaction.helper.path) else { throw UpdateFailure.helper }

        try Task.checkCancellation()
        let checksum = try await UpdateHTTP.download(release.checksumURL, limit: 4096)
        defer { try? FileManager.default.removeItem(at: checksum) }
        let expected = try release.expectedHash(from: Data(contentsOf: checksum))
        try Task.checkCancellation()

        progress(.download)
        let image = try await UpdateHTTP.download(release.dmgURL, limit: UpdatePackage.maximumBytes)
        var keepImage = false
        defer { if !keepImage { try? FileManager.default.removeItem(at: image) } }
        do {
            try transaction.prepare(image: image, hash: expected) { stage in
                switch stage {
                case .checkingImage: progress(.verification)
                case .staging: progress(.staging)
                case .backingUp: progress(.backup)
                }
            }
        } catch UpdateFailure.imageDetach {
            keepImage = true
            throw UpdateFailure.imageDetach
        }
        do {
            try await startHelper(transaction)
            return transaction
        } catch {
            transaction.discardCandidate()
            throw error
        }
    }

    private static func startHelper(_ transaction: UpdateTransaction) async throws {
        let process = Process()
        process.executableURL = transaction.helper
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]
        process.arguments = [transaction.id.uuidString, transaction.installedVersion, transaction.targetVersion,
                             String(getpid()), L10n.isChinese ? "zh" : "en"]
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { throw UpdateFailure.helper }
        try await waitForReady(process, transaction: transaction)
    }

    static func waitForReady(_ process: Process, transaction: UpdateTransaction) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while process.isRunning {
            try Task.checkCancellation()
            if transaction.helperIsReady { return }
            guard ContinuousClock.now < deadline else { throw UpdateFailure.helper }
            try await Task.sleep(for: .milliseconds(60))
        }
        throw process.terminationStatus == 75 ? UpdateFailure.unsafeToReplace : UpdateFailure.helper
    }

    static func failureMessage(_ error: Error) -> String {
        switch error {
        case UpdateFailure.invalidLocation:
            return L10n.localized(zh: "请从可写的「应用程序」文件夹启动 X Nook，或通过发布页手动更新。",
                                  en: "Run X Nook from a writable Applications folder, or update manually from Releases.")
        case UpdateFailure.unsafeToReplace:
            return L10n.localized(zh: "无法锁定应用，请确认其他安装已结束并检查写入权限。",
                                  en: "Could not lock the app. Finish any other installations and check write access.")
        case UpdateFailure.invalidVersion:
            return L10n.localized(zh: "安装包版本不符，请重新检查更新。", en: "The version does not match. Check again.")
        case UpdateFailure.invalidSignature:
            return L10n.localized(zh: "无法验证应用的发行签名，已停止安装。", en: "The publisher signature could not be verified.")
        case UpdateFailure.damagedDownload, OfficialReleases.Failure.invalidChecksum:
            return L10n.localized(zh: "安装包校验失败，旧版已保留。请重新下载。", en: "Checksum failed. The current version is intact. Download again.")
        case UpdateFailure.imageMount, UpdateFailure.imageDetach:
            return L10n.localized(zh: "无法挂载或推出安装镜像。请检查「访达」中的磁盘映像后重试。",
                                  en: "Could not mount or eject the disk image. Check Finder and try again.")
        case UpdateFailure.backup, UpdateFailure.staging:
            return L10n.localized(zh: "暂存或备份失败。请检查剩余空间和写入权限。", en: "Staging or backup failed. Check disk space and write access.")
        case UpdateFailure.helper:
            return L10n.localized(zh: "更新工具无法启动，请从发布页手动安装。", en: "The updater could not start. Install manually from Releases.")
        default:
            return L10n.localized(zh: "未能下载或安装更新。旧版仍可使用，请重试或打开发布页。",
                                  en: "The update could not be installed. Try again or open Releases. Your current version is intact.")
        }
    }
}
