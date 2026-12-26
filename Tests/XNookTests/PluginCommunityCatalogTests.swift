import CryptoKit
import XCTest
@testable import XNook

final class PluginCommunityCatalogTests: XCTestCase {
    private typealias Catalog = PluginCommunityCatalog
    private typealias Object = [String: Any]
    private let key = Curve25519.Signing.PrivateKey()
    private var publicKey: Data { key.publicKey.rawRepresentation }
    private let revocation: Object = ["id": "alice.delivery", "version": "1.0.0", "reason": "请更新到修复版"]

    private func manifest() throws -> PanelPluginManifest {
        var work = PanelPluginManifest.builtin(.countdown)
        work.id = try XCTUnwrap(PanelPluginWorkID(rawValue: "alice.delivery"))
        work.version = PanelPluginVersion(major: 1, minor: 1, patch: 0)
        return work
    }

    private func entry(_ bytes: Data) -> Object {
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        return ["manifest": bytes.base64EncodedString(), "size": bytes.count, "sha256": hash,
                "publishedOn": "2024-02-29", "updatedOn": "2025-03-02"]
    }

    private func payload(entries: [Object] = [], revoked: [Object] = []) -> Object {
        ["formatVersion": 1, "revision": 7, "entries": entries, "revoked": revoked]
    }

    private func json(_ object: Object) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func envelope(_ payload: Data) throws -> Object {
        ["payload": payload.base64EncodedString(), "signature": try key.signature(for: payload).base64EncodedString()]
    }

    private func verify(_ body: Data) throws -> Catalog {
        try Catalog.verify(json(envelope(body)), publicKey: publicKey)
    }

    private func assertRejected(_ object: Object, _ expected: Catalog.ValidationError,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertThrowsError(try verify(json(object)), file: file, line: line) {
            XCTAssertEqual($0 as? Catalog.ValidationError, expected, file: file, line: line)
        }
    }

    func testOriginalBytesAndOlderRevocationSurviveVerification() throws {
        let work = try manifest()
        let bytes = try work.encoded() + Data(" \n".utf8)
        var item = entry(bytes)
        let hash = try XCTUnwrap(item["sha256"] as? String)
        item["sha256"] = hash.uppercased()
        let body = try json(payload(entries: [item], revoked: [revocation])) + Data("\n".utf8)
        let catalog = try verify(body)
        XCTAssertEqual(catalog, try Catalog.decodePayload(body))
        XCTAssertEqual(catalog.revision, 7)
        XCTAssertEqual(catalog.entries, [.init(manifest: work, sha256: hash, publishedOn: "2024-02-29", updatedOn: "2025-03-02")])
        XCTAssertEqual(catalog.revoked, [.init(id: work.id, version: .init(major: 1, minor: 0, patch: 0), reason: "请更新到修复版")])
    }

    func testTrustComesOnlyFromSuppliedKeyBeforePayloadParsing() throws {
        let body = try json(payload())
        var file = try envelope(body)
        for wrongKey in [Data(), Data(repeating: 0, count: 32), Curve25519.Signing.PrivateKey().publicKey.rawRepresentation] {
            XCTAssertThrowsError(try Catalog.verify(json(file), publicKey: wrongKey)) {
                XCTAssertEqual($0 as? Catalog.ValidationError, .invalidSignature)
            }
        }
        for changed in [body + Data(" ".utf8), Data("invalid json".utf8)] {
            file["payload"] = changed.base64EncodedString()
            XCTAssertThrowsError(try Catalog.verify(json(file), publicKey: publicKey)) {
                XCTAssertEqual($0 as? Catalog.ValidationError, .invalidSignature)
            }
        }
    }

    func testEnvelopeAndCatalogSizeLimits() throws {
        let tooLarge = Data(repeating: 32, count: Catalog.maximumBytes + 1)
        XCTAssertThrowsError(try Catalog.verify(tooLarge, publicKey: publicKey)) {
            XCTAssertEqual($0 as? Catalog.ValidationError, .tooLarge)
        }
        XCTAssertThrowsError(try Catalog.decodePayload(tooLarge)) {
            XCTAssertEqual($0 as? Catalog.ValidationError, .tooLarge)
        }
        for field in ["payload", "signature", "publicKey"] {
            var file = try envelope(json(payload()))
            file[field] = "!"
            XCTAssertThrowsError(try Catalog.verify(json(file), publicKey: publicKey)) {
                XCTAssertEqual($0 as? Catalog.ValidationError, .invalidEnvelope)
            }
        }
        var bytes = try manifest().encoded()
        bytes.append(Data(repeating: 32, count: PanelPluginManifest.maximumBytes - bytes.count))
        XCTAssertNoThrow(try verify(json(payload(entries: [entry(bytes)]))))
        bytes.append(32)
        try assertRejected(payload(entries: [entry(bytes)]), .invalidEntry)
    }

    func testCatalogRequiresExactSchemaAndStrictPositiveIntegers() throws {
        let invalid: Object = ["formatVersion": 2, "revision": 0, "entries": [1], "revoked": NSNull(), "script": "ignored"]
        for (field, value) in invalid {
            var object = payload()
            object[field] = value
            try assertRejected(object, .invalidCatalog)
        }
        for (format, revision) in [("true", "1"), ("1.0", "1"), ("1", "-1"), ("1", "true"), ("1", "1.0"), ("1", "\"1\"")] {
            let body = Data("""
            {"formatVersion":\(format),"revision":\(revision),"entries":[],"revoked":[]}
            """.utf8)
            XCTAssertThrowsError(try verify(body)) {
                XCTAssertEqual($0 as? Catalog.ValidationError, .invalidCatalog)
            }
        }
    }

    func testSignedEntryStillRequiresCorrectDigestSizeAndDates() throws {
        let bytes = try manifest().encoded()
        let invalid: [(String, Any)] = [
            ("manifest", "!"), ("size", bytes.count - 1), ("size", true), ("sha256", "abc"),
            ("publishedOn", "2023-02-29"), ("publishedOn", "2025-3-01"), ("updatedOn", "2024-02-28"),
            ("updatedOn", "2025-13-01"), ("updatedOn", "2025-03-01T00:00:00Z"), ("url", "https://example.invalid")
        ]
        for (field, value) in invalid {
            var item = entry(bytes)
            item[field] = value
            try assertRejected(payload(entries: [item]), .invalidEntry)
        }
        var altered = entry(bytes)
        altered["sha256"] = String(repeating: "0", count: 64)
        try assertRejected(payload(entries: [altered]), .digestMismatch)
    }

    func testSignedManifestUsesLocalImportValidationIncludingHostCompatibility() throws {
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: manifest().encoded()) as? Object)
        raw["minimumHostVersion"] = "9999.0.0"
        let body = try json(payload(entries: [entry(json(raw))]))
        XCTAssertThrowsError(try verify(body)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .hostTooOld(required: "9999.0.0", current: PanelPluginHost.currentVersion.description))
        }
        raw["script"] = "ignored"
        XCTAssertThrowsError(try Catalog.decodePayload(json(payload(entries: [entry(json(raw))])))) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
    }

    func testDuplicateWorksAndConflictingRevocationsRejectWholeCatalog() throws {
        var work = try manifest()
        let current = try entry(work.encoded())
        work.version = .init(major: 1, minor: 0, patch: 0)
        let old = try entry(work.encoded())
        try assertRejected(payload(entries: [current, old]), .duplicateID)
        try assertRejected(payload(entries: [old], revoked: [revocation]), .conflictingRevocation)
        var repeated = revocation
        repeated["reason"] = "另一条原因"
        try assertRejected(payload(revoked: [revocation, repeated]), .conflictingRevocation)
    }

    func testRevocationsCannotTargetReservedIDsOrCarryExtraFields() throws {
        let invalid = [("id", "xnook.countdown"), ("id", "Invalid"), ("version", "1.0"), ("version", "01.0.0"),
                       ("reason", ""), ("reason", " "), ("reason", "第一行\n第二行"), ("reason", String(repeating: "a", count: 141)),
                       ("command", "ignored")]
        for (field, value) in invalid {
            var record = revocation
            record[field] = value
            try assertRejected(payload(revoked: [record]), .invalidRevocation)
        }
    }
}
