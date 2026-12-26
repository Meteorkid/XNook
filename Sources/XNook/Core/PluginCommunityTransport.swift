import CryptoKit
import Darwin
import Foundation

struct PluginCommunitySource: Codable, Equatable, Sendable {
    let url: URL
    let publicKey: Data
    var identity: String { PluginCommunityCatalog.sha256(of: publicKey) }

    init(address: String, encodedKey: String) throws {
        let link = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = encodedKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpoint = URL(string: link, encodingInvalidCharacters: false) else {
            throw PluginCommunityTransportError.invalidURL
        }
        guard let bytes = Data(base64Encoded: key), bytes.base64EncodedString() == key else {
            throw PluginCommunityTransportError.invalidKey
        }
        try self.init(url: endpoint, publicKey: bytes)
    }

    init(url: URL, publicKey: Data) throws {
        guard url.absoluteString.utf8.count <= 2048, url.baseURL == nil, url.scheme?.lowercased() == "https",
              let host = url.host(percentEncoded: false), !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              url.user == nil, url.password == nil, url.fragment == nil, url.query == nil else {
            throw PluginCommunityTransportError.invalidURL
        }
        guard publicKey.count == 32, publicKey.contains(where: { $0 != 0 }),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              key.rawRepresentation == publicKey else { throw PluginCommunityTransportError.invalidKey }
        self.url = url
        self.publicKey = publicKey
    }

    private enum CodingKeys: String, CodingKey { case url, publicKey }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let text = try values.decode(String.self, forKey: .url)
        guard let url = URL(string: text, encodingInvalidCharacters: false) else {
            throw PluginCommunityTransportError.invalidURL
        }
        let encoded = try values.decode(String.self, forKey: .publicKey)
        guard let key = PluginCommunityCatalog.base64(encoded) else {
            throw PluginCommunityTransportError.invalidKey
        }
        try self.init(url: url, publicKey: key)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(url.absoluteString, forKey: .url)
        try values.encode(publicKey.base64EncodedString(), forKey: .publicKey)
    }
}

enum PluginCommunityTransport {
    private final class TaskDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            let serverTrust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            completionHandler(serverTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
    }

    static func fetch(_ source: PluginCommunitySource) async throws -> Data {
        try await download(source, configuration: .ephemeral)
    }

    static func download(_ source: PluginCommunitySource, configuration: URLSessionConfiguration) async throws -> Data {
        try Task.checkCancellation()
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 30
        configuration.httpAdditionalHeaders = nil
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: source.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        let (bytes, response) = try await session.bytes(for: request, delegate: TaskDelegate())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == source.url else {
            throw PluginCommunityTransportError.invalidResponse
        }
        let limit = PluginCommunityCatalog.maximumBytes
        guard http.expectedContentLength <= Int64(limit) else { throw PluginCommunityCatalog.ValidationError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw PluginCommunityCatalog.ValidationError.tooLarge }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }
}

struct PluginCommunityCache: Sendable {
    private struct Record: Codable {
        let source: PluginCommunitySource
        let data: Data
    }

    // 信封以二进制原文保存，为来源和属性列表元数据留出空间。
    private static let maximumRecordBytes = PluginCommunityCatalog.maximumBytes + 16 * 1024
    private let directory: URL
    private let file: URL

    init(directory: URL, id: UUID? = nil) {
        self.directory = directory
        let name = id.map { "community-catalog-\($0.uuidString).plist" } ?? "community-catalog.plist"
        self.file = directory.appendingPathComponent(name, isDirectory: false)
    }

    func snapshot(_ id: UUID) -> Self { Self(directory: directory, id: id) }

    /// 只恢复来源和信封原文，调用方仍须验签并检查目录版本。
    func read() throws -> (source: PluginCommunitySource, data: Data)? {
        guard directory.isFileURL else { throw PluginCommunityTransportError.invalidCache }
        let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw PluginCommunityTransportError.invalidCache
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= Self.maximumRecordBytes,
              let bytes = try? handle.read(upToCount: Self.maximumRecordBytes + 1), bytes.count == info.st_size,
              let record = try? PropertyListDecoder().decode(Record.self, from: bytes),
              !record.data.isEmpty, record.data.count <= PluginCommunityCatalog.maximumBytes else {
            throw PluginCommunityTransportError.invalidCache
        }
        return (record.source, record.data)
    }

    func write(source: PluginCommunitySource, data: Data) throws {
        guard data.count <= PluginCommunityCatalog.maximumBytes else { throw PluginCommunityCatalog.ValidationError.tooLarge }
        guard directory.isFileURL, !data.isEmpty else { throw PluginCommunityTransportError.invalidCache }
        let bytes = try PropertyListEncoder().encode(Record(source: source, data: data))
        guard bytes.count <= Self.maximumRecordBytes else { throw PluginCommunityTransportError.invalidCache }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
    }

    func clear() throws {
        // unlink 仅移除这一项，异常目录不能触发递归删除。
        guard directory.isFileURL, Darwin.unlink(file.path) == 0 || errno == ENOENT else {
            throw PluginCommunityTransportError.invalidCache
        }
    }
}

enum PluginCommunityTransportError: LocalizedError, Equatable {
    case invalidURL, invalidKey, invalidResponse, invalidCache

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L10n.localized(zh: "请输入不含凭据、查询参数或片段的 HTTPS 目录地址。",
                                  en: "Use an HTTPS catalog URL without credentials, a query, or a fragment.")
        case .invalidKey:
            return L10n.localized(zh: "请输入 Base64 编码的 32 字节 Ed25519 公钥。",
                                  en: "Enter a Base64-encoded 32-byte Ed25519 public key.")
        case .invalidResponse:
            return L10n.localized(zh: "目录服务器必须直接返回 HTTP 200，不支持重定向。",
                                  en: "The catalog server must return HTTP 200 without redirects.")
        case .invalidCache:
            return L10n.localized(zh: "社区目录缓存无效或无法访问。", en: "The community catalog cache is invalid or inaccessible.")
        }
    }
}
