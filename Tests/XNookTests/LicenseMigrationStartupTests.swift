import XCTest
import CryptoKit
import MeteorLicenseCore
@testable import XNook

@MainActor
final class LicenseMigrationStartupTests: XCTestCase {
    func testStartupWaitsForExpiredLegacyRecordThenRefreshesItsToken() async throws {
        let key = Curve25519.Signing.PrivateKey()
        let device = String(repeating: "b", count: 64)
        let now = Date().timeIntervalSince1970
        let oldLease = try lease(key: key, device: device, issuedAt: now - 3600,
                                 expiresAt: now - 60, entitlement: now + 7200)
        let freshLease = try lease(key: key, device: device, issuedAt: now,
                                   expiresAt: now + 3600, entitlement: now + 7200)
        let legacy = try JSONSerialization.data(withJSONObject: [
            "lease": oldLease, "deviceToken": "legacy-fixture-token", "lastSeen": now - 60,
            "serverBlocked": false,
        ])
        let startedLoading = expectation(description: "旧记录读取已进入后台，但尚未返回")
        let requestBeforeMigration = expectation(description: "迁移完成前不能发送空 token 的试用请求")
        requestBeforeMigration.isInverted = true
        let active = expectation(description: "迁移 token 在线刷新后恢复允许访问")
        let gate = LegacyLoadGate(data: legacy, started: startedLoading)
        defer { gate.release() }
        let store = MigrationMemoryStore()
        let transport = MigrationHTTPTransport(response: try JSONSerialization.data(withJSONObject: [
            "lease": freshLease, "deviceToken": "renewed-fixture-token",
        ]), onRequest: {
            if !gate.isReleased { requestBeforeMigration.fulfill() }
        })
        let session = SoftwareLicenseSession(productId: "xnook", deviceId: device, deviceName: "Migration Fixture",
            publicKeyBase64: key.publicKey.rawRepresentation.base64EncodedString(),
            api: SoftwareLicenseAPI(baseURL: URL(string: "https://license-fixture.invalid")!, transport: transport),
            store: store)
        let manager = LicenseManager(session: session, workspaceNotifications: NotificationCenter())
        defer { manager.stopMonitoring() }
        var accessTransitions: [Bool] = []
        manager.onAccessChange = { allowed in
            accessTransitions.append(allowed)
            if allowed { active.fulfill() }
        }

        manager.migrateLegacyRecord(into: store) { gate.load() }
        await fulfillment(of: [startedLoading], timeout: 2)
        XCTAssertTrue(manager.isRecoveringAuthorization)
        XCTAssertFalse(manager.shouldPresentInitialActivationWindow)
        XCTAssertFalse(manager.offersDirectActivation)
        manager.startMonitoring()
        await fulfillment(of: [requestBeforeMigration], timeout: 0.1)
        XCTAssertTrue(transport.requests.isEmpty, "后台迁移未返回，不能抢先申请新试用")
        XCTAssertFalse(manager.state.allowsAccess)

        gate.release()
        await fulfillment(of: [active], timeout: 2)

        XCTAssertEqual(transport.requests.count, 1)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/software-licenses/refresh")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["productId": "xnook", "deviceId": device, "deviceName": "Migration Fixture",
                              "deviceToken": "legacy-fixture-token"])
        XCTAssertTrue(manager.state.allowsAccess)
        XCTAssertTrue(manager.isLicensed)
        XCTAssertEqual(accessTransitions, [true])
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(store.load())) as? [String: Any])
        XCTAssertEqual(saved["deviceToken"] as? String, "renewed-fixture-token")
    }

    private func lease(key: Curve25519.Signing.PrivateKey, device: String,
                       issuedAt: TimeInterval, expiresAt: TimeInterval, entitlement: TimeInterval) throws -> String {
        let payload: [String: Any] = ["version": 1, "productId": "xnook", "deviceId": device,
            "licenseId": "migration-fixture", "kind": "monthly", "issuedAt": issuedAt,
            "expiresAt": expiresAt, "entitlementExpiresAt": entitlement]
        let body = base64URL(try JSONSerialization.data(withJSONObject: payload))
        return "MSL1.\(body).\(base64URL(try key.signature(for: Data("MSL1.\(body)".utf8))))"
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

private final class LegacyLoadGate: @unchecked Sendable {
    private let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let data: Data
    private let started: XCTestExpectation
    private var released = false

    init(data: Data, started: XCTestExpectation) { self.data = data; self.started = started }

    var isReleased: Bool { lock.withLock { released } }

    func load() -> Data? {
        started.fulfill()
        guard gate.wait(timeout: .now() + 5) == .success else { return nil }
        return data
    }

    func release() {
        let shouldSignal = lock.withLock {
            guard !released else { return false }
            released = true
            return true
        }
        if shouldSignal { gate.signal() }
    }
}

private final class MigrationMemoryStore: LicenseCredentialStore {
    private var data: Data?
    func load() throws -> Data? { data }
    func save(_ data: Data) throws { self.data = data }
    func delete() throws { data = nil }
}

private final class MigrationHTTPTransport: SoftwareLicenseTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var capturedRequests: [URLRequest] = []
    private let response: Data
    private let onRequest: @Sendable () -> Void

    init(response: Data, onRequest: @escaping @Sendable () -> Void) {
        self.response = response
        self.onRequest = onRequest
    }

    var requests: [URLRequest] { lock.withLock { capturedRequests } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { capturedRequests.append(request) }
        onRequest()
        guard let url = request.url else { throw URLError(.badURL) }
        // 试用已使用的旧设备必须刷新；这条模拟失败路径不能意外授予访问权。
        let correctEndpoint = url.lastPathComponent == "refresh"
        let data = correctEndpoint ? response : Data("{\"code\":\"trial_used\",\"message\":\"Fixture trial already used\"}".utf8)
        return (data, HTTPURLResponse(url: url, statusCode: correctEndpoint ? 200 : 403,
                                      httpVersion: nil, headerFields: nil)!)
    }
}
