import Foundation
import XNookUpdateKit

/// 只信任本仓库的稳定版本。下载地址由版本生成，永不把远端提供的任意 URL 交给安装器。
struct OfficialReleases: Equatable, Sendable {
    static let siteLatestURL = URL(string: "https://www.imagentx.top/downloads/xnook/mac/latest.json")!
    static let siteMacPrefix = "/downloads/xnook/mac/"
    static let latestPage = URL(string: "https://github.com/Meteorkid/XNook/releases/latest")!
    static let latestAPI = URL(string: "https://api.github.com/repos/Meteorkid/XNook/releases/latest")!
    private static let releases = latestPage.deletingLastPathComponent()
    let version: String

    init?(tag: String) {
        guard tag.first == "v", tag.utf8.count <= 42 else { return nil }
        let version = String(tag.dropFirst())
        guard UpdateTransaction.versionParts(version) != nil else { return nil }
        self.version = version
    }

    var tag: String { "v" + version }
    var page: URL { Self.releases.appendingPathComponent("tag/\(tag)") }
    var dmgURL: URL { asset("XNook-\(version).dmg") }
    var checksumURL: URL { asset("SHA256SUMS-\(version).txt") }

    private func asset(_ name: String) -> URL {
        Self.releases.appendingPathComponent("download/\(tag)/\(name)")
    }

    func expectedHash(from data: Data) throws -> String {
        guard data.count <= 4096, let text = String(data: data, encoding: .utf8) else {
            throw Failure.invalidChecksum
        }
        let fields = text.split(whereSeparator: \.isWhitespace)
        guard fields.count == 2, fields[1] == dmgURL.lastPathComponent,
              fields[0].count == 64, fields[0].allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw Failure.invalidChecksum
        }
        return fields[0].lowercased()
    }

    static func from(page: URL) -> Self? {
        guard let release = Self(tag: page.lastPathComponent),
              release.page.absoluteString == page.absoluteString else { return nil }
        return release
    }

    enum Failure: Error {
        case rateLimited, invalidRelease, unavailable, invalidChecksum
    }

    typealias Request = (URLRequest) async throws -> (Data, HTTPURLResponse)

    private struct SiteLatestPayload: Decodable {
        let tagName: String
        let version: String
        let dmgURL: URL
        let checksumURL: URL

        private enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case version
            case dmgURL = "dmg_url"
            case checksumURL = "checksum_url"
        }
    }

    static func isAllowedSiteAsset(_ url: URL, expectedName: String) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.lowercased() == "www.imagentx.top"
            && url.user == nil && url.password == nil && url.port == nil
            && url.query == nil && url.fragment == nil
            && url.path == siteMacPrefix + expectedName
    }

    static func parseSiteLatest(_ data: Data) -> UpdateManager.ReleaseInfo? {
        guard let payload = try? JSONDecoder().decode(SiteLatestPayload.self, from: data),
              let release = OfficialReleases(tag: payload.tagName),
              release.version == payload.version,
              isAllowedSiteAsset(payload.dmgURL, expectedName: release.dmgURL.lastPathComponent),
              isAllowedSiteAsset(payload.checksumURL, expectedName: release.checksumURL.lastPathComponent) else {
            return nil
        }
        let assets = [
            UpdateManager.ReleaseInfo.Asset(name: payload.dmgURL.lastPathComponent, browserDownloadURL: payload.dmgURL),
            UpdateManager.ReleaseInfo.Asset(name: payload.checksumURL.lastPathComponent, browserDownloadURL: payload.checksumURL),
        ]
        return .init(tagName: release.tag, htmlURL: release.page, publishedAt: nil, assets: assets, body: nil)
    }

    @MainActor
    static func latest(request: Request = UpdateHTTP.metadata) async throws -> UpdateManager.ReleaseInfo {
        // 优先直连官网自托管更新源（国内免代理），校验路径与文件名后再交由安装器做 SHA-256 与签名校验。
        do {
            var siteReq = UpdateHTTP.request(siteLatestURL)
            siteReq.timeoutInterval = 6
            siteReq.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await request(siteReq)
            try check(response)
            if response.url == siteLatestURL, let parsed = parseSiteLatest(data) {
                return parsed
            }
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            try Task.checkCancellation()
            if (error as? URLError)?.code == .notConnectedToInternet { throw error }
        }

        // 官网不可用时回退 GitHub：正常路径不消耗 API 的匿名配额。
        do {
            var head = UpdateHTTP.request(latestPage)
            head.httpMethod = "HEAD"
            let (_, response) = try await request(head)
            try check(response)
            guard let url = response.url, let release = from(page: url) else { throw Failure.invalidRelease }
            let assets = [release.dmgURL, release.checksumURL].map {
                UpdateManager.ReleaseInfo.Asset(name: $0.lastPathComponent, browserDownloadURL: $0)
            }
            return .init(tagName: release.tag, htmlURL: release.page, publishedAt: nil, assets: assets, body: nil)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            try Task.checkCancellation()
            if (error as? URLError)?.code == .notConnectedToInternet { throw error }
        }

        var api = UpdateHTTP.request(latestAPI)
        api.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await request(api)
        try check(response)
        let result = try UpdateManager.githubReleaseDecoder.decode(UpdateManager.ReleaseInfo.self, from: data)
        guard response.url == latestAPI, result.officialRelease != nil else {
            throw Failure.invalidRelease
        }
        return result
    }

    static func check(_ response: HTTPURLResponse) throws {
        if response.statusCode == 429 ||
            (response.statusCode == 403 && response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0") {
            throw Failure.rateLimited
        }
        guard response.statusCode == 200 else { throw Failure.unavailable }
    }
}

/// 检查和下载使用独立的无凭据会话，不把 GitHub 登录状态或其他接口的请求头带到下载站。
enum UpdateHTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config)
    }()

    static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("X-Nook", forHTTPHeaderField: "User-Agent")
        return request
    }

    static func metadata(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request, delegate: ReleaseRedirects())
        guard let http = response as? HTTPURLResponse, data.count <= 1_048_576 else {
            throw OfficialReleases.Failure.invalidRelease
        }
        return (data, http)
    }

    static func download(_ url: URL, limit: Int64) async throws -> URL {
        let policy = ReleaseRedirects(asset: url, limit: limit)
        var download = request(url)
        download.timeoutInterval = 30
        let (file, response) = try await session.download(for: download, delegate: policy)
        do {
            guard let http = response as? HTTPURLResponse, let destination = http.url,
                  policy.permits(destination) else { throw OfficialReleases.Failure.invalidRelease }
            try OfficialReleases.check(http)
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= limit else { throw UpdateFailure.damagedDownload }
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }
}

final class ReleaseRedirects: NSObject, URLSessionDownloadDelegate {
    private let asset: URL?
    private let limit: Int64

    init(asset: URL? = nil, limit: Int64 = UpdatePackage.maximumBytes) {
        self.asset = asset
        self.limit = limit
    }

    func permits(_ url: URL) -> Bool {
        guard let asset else {
            return url == OfficialReleases.siteLatestURL || OfficialReleases.from(page: url) != nil
        }
        if url == asset { return true }
        return url.scheme == "https" && url.user == nil && url.password == nil && url.port == nil
            && ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let allowedOrigin = asset ?? OfficialReleases.latestPage
        guard task.originalRequest?.url == allowedOrigin || (asset == nil && task.originalRequest?.url == OfficialReleases.siteLatestURL),
              let url = request.url, permits(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if max(totalBytesWritten, totalBytesExpectedToWrite) > limit { downloadTask.cancel() }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // download(for:delegate:) 将临时文件 URL 返回给调用者。
    }
}
