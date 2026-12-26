import CryptoKit
import XCTest
@testable import XNook

final class PluginCommunityTransportTests: XCTestCase {
    private let publicKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var cache: PluginCommunityCache { PluginCommunityCache(directory: directory) }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func source(_ path: String = "catalog") throws -> PluginCommunitySource {
        let url = try XCTUnwrap(URL(string: "https://catalog.invalid/\(path)"))
        return try PluginCommunitySource(url: url, publicKey: publicKey)
    }

    func testIdentityIsBoundToRawPublicKeyOnly() throws {
        let first = try source()
        let expected = SHA256.hash(data: publicKey).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(first.identity, expected)
        XCTAssertEqual(first.identity, try source("mirror").identity)
        XCTAssertEqual(try JSONDecoder().decode(PluginCommunitySource.self, from: JSONEncoder().encode(first)), first)
    }

    func testSourceValidationAlsoAppliesWhenDecoding() throws {
        func decode(_ url: String, key: String) throws -> PluginCommunitySource {
            let bytes = try JSONEncoder().encode(["url": url, "publicKey": key])
            return try JSONDecoder().decode(PluginCommunitySource.self, from: bytes)
        }
        let encoded = publicKey.base64EncodedString()
        let invalid = ["http://catalog.invalid", "file:///catalog", "catalog", "https:///catalog",
                       "https://user:pass@catalog.invalid", "https://@catalog.invalid", "https://cat%20alog.invalid",
                       "https://catalog.invalid/?", "https://catalog.invalid/?token=private",
                       "https://catalog.invalid/#", "https://catalog.invalid/#section"]
        for text in invalid {
            let url = try XCTUnwrap(URL(string: text))
            XCTAssertThrowsError(try PluginCommunitySource(url: url, publicKey: publicKey), text)
            XCTAssertThrowsError(try decode(text, key: encoded), text)
        }
        let url = try source().url
        for key in [Data(), Data(repeating: 0, count: 32), publicKey.dropLast(), publicKey + Data([1])] {
            XCTAssertThrowsError(try PluginCommunitySource(url: url, publicKey: key))
            XCTAssertThrowsError(try decode(url.absoluteString, key: key.base64EncodedString()))
        }
        XCTAssertThrowsError(try decode(url.absoluteString, key: String(encoded.dropLast(2)) + "B="))
    }

    private func download(_ path: String, configuration: URLSessionConfiguration = .ephemeral) async throws -> Data {
        configuration.protocolClasses = [CatalogProtocol.self]
        return try await PluginCommunityTransport.download(source(path), configuration: configuration)
    }

    func testDownloadWithoutCookiesCredentialsOrSystemCache() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["Authorization": "test", "Cookie": "test=1"]
        let data = try await download("catalog", configuration: configuration)
        XCTAssertEqual(data, Data("catalog".utf8))
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCredentialStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
        XCTAssertLessThanOrEqual(configuration.timeoutIntervalForResource, 30)
    }

    func testNon200AndRedirectAreRejected() async throws {
        for path in ["partial", "redirect", "missing"] {
            do {
                _ = try await download(path)
                XCTFail("Accepted \(path)")
            } catch {
                XCTAssertEqual(error as? PluginCommunityTransportError, .invalidResponse, path)
            }
        }
    }

    func testBothDeclaredAndStreamedSizesAreBounded() async throws {
        let exact = try await download("exact")
        XCTAssertEqual(exact.count, PluginCommunityCatalog.maximumBytes)
        for path in ["declared", "unbounded"] {
            do {
                _ = try await download(path)
                XCTFail("Accepted \(path)")
            } catch {
                XCTAssertEqual(error as? PluginCommunityCatalog.ValidationError, .tooLarge, path)
            }
        }
    }

    func testCancelledRequestDoesNotStartLoading() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await download("cancelled")
        }
        do {
            _ = try await task.value
            XCTFail("Ignored cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testCancellationWhileWaitingForMoreBytes() async throws {
        let started = expectation(forNotification: CatalogProtocol.stalled, object: nil)
        let task = Task { try await download("stalled") }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Returned a partial catalog")
        } catch {
            XCTAssertTrue(error is CancellationError || (error as? URLError)?.code == .cancelled)
        }
    }

    func testCacheReplacesSourceAndEnvelopeTogetherAndRejectsInvalidWrites() throws {
        XCTAssertNil(try cache.read())
        try cache.clear()
        let first = try source()
        let second = try source("mirror")
        let bytes = Data(repeating: 255, count: PluginCommunityCatalog.maximumBytes)
        try cache.write(source: first, data: Data([1]))
        try cache.write(source: second, data: bytes)
        XCTAssertThrowsError(try cache.write(source: first, data: Data()))
        XCTAssertThrowsError(try cache.write(source: first, data: bytes + Data([0])))
        let result = try XCTUnwrap(cache.read())
        XCTAssertEqual(result.source, second)
        XCTAssertEqual(result.data, bytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 1)
        let unrelated = directory.appendingPathComponent("unrelated")
        try Data([42]).write(to: unrelated)
        try cache.clear()
        try cache.clear()
        XCTAssertNil(try cache.read())
        XCTAssertEqual(try Data(contentsOf: unrelated), Data([42]))
    }

    func testCacheRejectsMalformedOversizedAndNonRegularFilesWithoutRecursiveRemoval() throws {
        let files = FileManager.default
        try cache.write(source: source(), data: Data([1]))
        let file = try XCTUnwrap(files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        try Data("corrupt".utf8).write(to: file)
        XCTAssertThrowsError(try cache.read())
        try Data(repeating: 0, count: PluginCommunityCatalog.maximumBytes * 2).write(to: file)
        XCTAssertThrowsError(try cache.read())
        try cache.clear()
        let other = directory.appendingPathComponent("other")
        try Data([23]).write(to: other)
        try files.createSymbolicLink(at: file, withDestinationURL: other)
        XCTAssertThrowsError(try cache.read())
        try cache.clear()
        XCTAssertEqual(try Data(contentsOf: other), Data([23]))
        try files.createDirectory(at: file, withIntermediateDirectories: false)
        let inside = file.appendingPathComponent("keep")
        try Data([9]).write(to: inside)
        XCTAssertThrowsError(try cache.read())
        XCTAssertThrowsError(try cache.clear())
        XCTAssertEqual(try Data(contentsOf: inside), Data([9]))
    }
}

// 仅拦截本次临时会话，不向系统全局注册，也不放开 HTTP。
private final class CatalogProtocol: URLProtocol {
    static let stalled = Notification.Name("PluginCommunityTransportTests.stalled")
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let client else { return }
        XCTAssertEqual(url.scheme, "https")
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let path = url.lastPathComponent
        let limit = PluginCommunityCatalog.maximumBytes
        let code = ["partial": 206, "redirect": 302, "missing": 404][path] ?? 200
        var headers: [String: String] = [:]
        if path == "declared" { headers["Content-Length"] = String(limit + 1) }
        let target = url.deletingLastPathComponent().appendingPathComponent("followed")
        if path == "redirect" { headers["Location"] = target.absoluteString }
        guard let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers) else {
            return XCTFail("Invalid mock response")
        }
        if path == "redirect" {
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        switch path {
        case "exact", "unbounded":
            client.urlProtocol(self, didLoad: Data(repeating: 1, count: limit))
            if path == "unbounded" { client.urlProtocol(self, didLoad: Data([2])) }
        case "stalled":
            client.urlProtocol(self, didLoad: Data([1]))
            NotificationCenter.default.post(name: Self.stalled, object: nil)
            return
        case "cancelled", "followed":
            XCTFail("Unexpected request for \(path)")
        default:
            client.urlProtocol(self, didLoad: Data(path.utf8))
        }
        client.urlProtocolDidFinishLoading(self)
    }
}
