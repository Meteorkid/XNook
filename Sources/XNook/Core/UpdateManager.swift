import AppKit
import Foundation
import Observation
import XNookUpdateKit

@MainActor
@Observable
final class UpdateManager {
    typealias ReleaseFetcher = () async throws -> Data

    struct ReleaseInfo: Codable, Equatable {
        let tagName: String
        let htmlURL: URL
        let publishedAt: Date?
        let assets: [Asset]
        let body: String?
        var isDraft: Bool? = nil
        var isPrerelease: Bool? = nil

        struct Asset: Codable, Equatable {
            let name: String
            let browserDownloadURL: URL

            private enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }

        private enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case publishedAt = "published_at"
            case assets
            case body
            case isDraft = "draft"
            case isPrerelease = "prerelease"
        }

        var normalizedVersion: String {
            UpdateManager.normalize(version: tagName)
        }

        var dmgURL: URL? {
            assets.first(where: { $0.name.hasSuffix(".dmg") })?.browserDownloadURL
        }

        var officialRelease: OfficialReleases? {
            guard isDraft != true, isPrerelease != true, let release = OfficialReleases(tag: tagName),
                  htmlURL == release.page else { return nil }
            return release
        }
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case updateAvailable(version: String)
        case installing(stage: String)
        case failed(message: String)
    }

    static let githubReleaseDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    var state: State = .idle
    var latestRelease: ReleaseInfo?
    var lastCheckedAt: Date?
    let currentVersion: String

    /// 是否开启自动检查更新
    var autoCheckForUpdates: Bool {
        get { UserDefaults.standard.bool(forKey: "autoCheckForUpdates") }
        set { UserDefaults.standard.set(newValue, forKey: "autoCheckForUpdates") }
    }

    @ObservationIgnored private let fetchRelease: () async throws -> ReleaseInfo
    @ObservationIgnored private var autoCheckTimer: Timer?
    @ObservationIgnored private var pending: UpdateTransaction?
    @ObservationIgnored private var activeInstall: UUID?
    private var preparation: Task<UpdateTransaction, Error>?

    init(currentVersion: String? = nil, fetchReleaseData: ReleaseFetcher? = nil) {
        let bundled = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        self.currentVersion = Self.normalize(version: currentVersion ?? bundled ?? "0.0.0")
        self.fetchRelease = {
            if let fetchReleaseData {
                return try Self.githubReleaseDecoder.decode(ReleaseInfo.self, from: await fetchReleaseData())
            }
            return try await OfficialReleases.latest()
        }
        // 注册默认设置
        UserDefaults.standard.register(defaults: [
            "autoCheckForUpdates": true
        ])
    }

    /// 启动自动检查更新（应用启动时调用）
    func startAutoCheck() {
        stopAutoCheck()
        guard autoCheckForUpdates else { return }

        // 启动时立即检查一次
        Task { @MainActor in
            await checkForUpdates()
        }

        // 每 24 小时检查一次
        autoCheckTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.autoCheckForUpdates else { return }
                await self.checkForUpdates()
            }
        }
    }

    /// 停止自动检查
    func stopAutoCheck() {
        autoCheckTimer?.invalidate()
        autoCheckTimer = nil
    }

    nonisolated static func normalize(version: String) -> String {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first == "v" || first == "V" else {
            return trimmed
        }
        return String(trimmed.dropFirst())
    }

    nonisolated static func isRemoteVersionNewer(_ remote: String, than local: String) -> Bool {
        guard let remoteParts = normalizedVersionParts(remote),
              let localParts = normalizedVersionParts(local) else {
            return false
        }

        let upperBound = max(remoteParts.count, localParts.count)
        for index in 0..<upperBound {
            let remotePart = index < remoteParts.count ? remoteParts[index] : 0
            let localPart = index < localParts.count ? localParts[index] : 0

            if remotePart > localPart { return true }
            if remotePart < localPart { return false }
        }

        return false
    }

    var isBusy: Bool {
        switch state {
        case .checking, .installing: return true
        default: return false
        }
    }

    var availableUpdate: OfficialReleases? {
        guard let release = latestRelease?.officialRelease,
              Self.isRemoteVersionNewer(release.version, than: currentVersion) else { return nil }
        return release
    }

    var releasePage: URL {
        latestRelease?.officialRelease?.page ?? OfficialReleases.latestPage
    }

    var canCancelUpdate: Bool { preparation != nil && pending == nil }

    func cancelUpdate() {
        preparation?.cancel()
    }

    func installUpdate(prepare: @escaping UpdateInstaller.Prepare = UpdateInstaller.prepare,
                       requestExit: @MainActor () -> Void = { NSApp.terminate(nil) }) async {
        guard !isBusy, let release = availableUpdate else { return }
        let token = UUID()
        activeInstall = token
        state = .installing(stage: UpdateInstaller.Stage.checksum.title)
        let report: UpdateInstaller.Progress = { [weak self] step in
            Task { @MainActor in
                guard let self, self.activeInstall == token, self.pending == nil else { return }
                self.state = .installing(stage: step.title)
            }
        }
        let task = Task { [currentVersion] in try await prepare(release, currentVersion, report) }
        preparation = task
        defer { activeInstall = nil; preparation = nil }
        do {
            let plan = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            guard !task.isCancelled else {
                plan.discardCandidate()
                throw CancellationError()
            }
            pending = plan
            state = .installing(stage: UpdateInstaller.Stage.restart.title)
            requestExit()
        } catch {
            if task.isCancelled, (error as? UpdateFailure) != .imageDetach {
                state = .updateAvailable(version: release.version)
            } else {
                state = .failed(message: UpdateInstaller.failureMessage(error))
            }
        }
    }

    /// 只允许从正常退出流程交给更新助手。笔记保存失败时不提供丢弃草稿的捷径。
    func finishUpdateBeforeQuit(notesSaved: Bool, handOff: (UpdateTransaction) throws -> Void = { try $0.approveExit() }) -> Bool? {
        guard case .installing = state else { return nil }
        guard let plan = pending else { return false }
        pending = nil
        if notesSaved {
            do {
                try handOff(plan)
                return true
            } catch {
                state = .failed(message: UpdateInstaller.failureMessage(error))
            }
        } else {
            state = .failed(message: L10n.notesSaveFailed)
        }
        plan.discardCandidate()
        return false
    }

    func checkForUpdates() async {
        guard !isBusy else { return }
        state = .checking

        do {
            let release = try await fetchRelease()
            try Task.checkCancellation()
            applyCheckResult(release)
        } catch is CancellationError {
            state = .idle
        } catch let urlError as URLError where urlError.code == .cancelled {
            state = .idle
        } catch {
            latestRelease = nil
            state = .failed(message: Self.message(for: error))
            lastCheckedAt = Date()
        }
    }

    func applyCheckResult(_ release: ReleaseInfo) {
        latestRelease = release
        lastCheckedAt = Date()

        guard Self.normalizedVersionParts(release.normalizedVersion) != nil else {
            state = .failed(message: L10n.malformedReleaseVersion(release.tagName))
            return
        }

        guard Self.isRemoteVersionNewer(release.normalizedVersion, than: currentVersion) else {
            state = .upToDate
            return
        }

        state = .updateAvailable(version: release.normalizedVersion)
    }

    nonisolated private static func normalizedVersionParts(_ version: String) -> [Int]? {
        let components = normalize(version: version).split(separator: ".", omittingEmptySubsequences: false)
        guard !components.isEmpty else { return nil }

        var parts: [Int] = []
        parts.reserveCapacity(components.count)

        for component in components {
            guard !component.isEmpty else { return nil }
            guard component.allSatisfy(\.isNumber) else { return nil }
            guard let value = Int(component) else { return nil }
            parts.append(value)
        }

        return parts
    }

    private static func message(for error: Error) -> String {
        if case OfficialReleases.Failure.rateLimited = error {
            return L10n.localized(zh: "GitHub 暂时限制请求，请稍后重试或打开发布页。", en: "GitHub is rate limiting requests. Try later or open Releases.")
        }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost:
            return L10n.localized(zh: "网络已断开，连接后请重试。", en: "You’re offline. Reconnect and try again.")
        case .timedOut:
            return L10n.localized(zh: "连接 GitHub 超时，请稍后重试。", en: "GitHub timed out. Please try again.")
        default:
            return L10n.updateCheckFailed
        }
    }

}
