import CryptoKit
import Foundation

/// 目录直接携带作品原文，校验和安装之间无需再次下载。
struct PluginCommunityCatalog: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let manifest: PanelPluginManifest
        let sha256: String
        let publishedOn: String
        let updatedOn: String
    }

    struct Release: Hashable, Codable, Sendable {
        let id: PanelPluginWorkID
        let version: PanelPluginVersion
    }

    /// 插件库只需读订阅中的撤回名单，不访问目录文件或联网。
    struct WithdrawalPolicy: Codable, Sendable {
        static let storageKey = "pluginCommunity.subscription.v1"
        let publisher: String
        let releases: Set<Release>

        static func read(_ data: Data) -> Self? {
            struct Receipt: Decodable { let policy: WithdrawalPolicy }
            guard data.count <= PluginCommunityCatalog.maximumBytes else { return nil }
            return try? JSONDecoder().decode(Receipt.self, from: data).policy
        }
    }

    struct Revocation: Equatable, Sendable {
        let id: PanelPluginWorkID
        let version: PanelPluginVersion
        let reason: String
        var release: Release { Release(id: id, version: version) }
    }

    static let maximumBytes = 1024 * 1024
    let revision: Int
    let entries: [Entry]
    let revoked: [Revocation]

    private typealias Object = [String: Any]

    static func verify(_ data: Data, publicKey: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw ValidationError.tooLarge }
        guard let envelope = try? JSONSerialization.jsonObject(with: data) as? Object,
              Set(envelope.keys) == ["payload", "signature"],
              let payload = base64(envelope["payload"]),
              let signature = base64(envelope["signature"]) else { throw ValidationError.invalidEnvelope }
        // 只用调用方提供的公钥，签名覆盖原始字节，验签前不解析内容。
        guard signature.count == 64, publicKey.count == 32, publicKey.contains(where: { $0 != 0 }),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey),
              key.isValidSignature(signature, for: payload) else { throw ValidationError.invalidSignature }
        return try decodePayload(payload)
    }

    /// 仅供应用内置资源和验签通过的内容使用。远程及缓存文件一律从 verify 进入。
    static func decodePayload(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw ValidationError.tooLarge }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? Object,
              Set(object.keys) == ["formatVersion", "revision", "entries", "revoked"],
              strictInt(object["formatVersion"]) == 1,
              let revision = strictInt(object["revision"]), revision > 0,
              let items = object["entries"] as? [Object],
              let removals = object["revoked"] as? [Object] else { throw ValidationError.invalidCatalog }

        var listed: [PanelPluginWorkID: PanelPluginVersion] = [:]
        let entries = try items.map { item in
            let entry = try decodeEntry(item)
            let id = entry.manifest.id
            guard listed[id] == nil else { throw ValidationError.duplicateID }
            listed[id] = entry.manifest.version
            return entry
        }
        var withdrawn = Set<Release>()
        let revoked = try removals.map { item in
            let record = try decodeRevocation(item)
            guard listed[record.id] != record.version,
                  withdrawn.insert(record.release).inserted else {
                throw ValidationError.conflictingRevocation
            }
            return record
        }
        return Self(revision: revision, entries: entries, revoked: revoked)
    }

    private static func decodeEntry(_ item: Object) throws -> Entry {
        guard Set(item.keys) == ["manifest", "sha256", "size", "publishedOn", "updatedOn"],
              let size = strictInt(item["size"]), (1...PanelPluginManifest.maximumBytes).contains(size),
              let bytes = base64(item["manifest"]), bytes.count == size,
              let hash = item["sha256"] as? String, hash.utf8.count == 64,
              let published = dateString(item["publishedOn"]),
              let updated = dateString(item["updatedOn"]), published <= updated else {
            throw ValidationError.invalidEntry
        }
        let digest = sha256(of: bytes)
        guard hash.lowercased() == digest else { throw ValidationError.digestMismatch }
        return Entry(manifest: try PanelPluginManifest.decode(bytes), sha256: digest,
                     publishedOn: published, updatedOn: updated)
    }

    private static func decodeRevocation(_ item: Object) throws -> Revocation {
        guard Set(item.keys) == ["id", "version", "reason"],
              let rawID = item["id"] as? String, let id = PanelPluginWorkID(rawValue: rawID), !id.isReserved,
              let rawVersion = item["version"] as? String, let version = PanelPluginVersion(string: rawVersion),
              let reason = item["reason"] as? String, (1...140).contains(reason.count),
              reason == reason.trimmingCharacters(in: .whitespacesAndNewlines),
              reason.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil else {
            throw ValidationError.invalidRevocation
        }
        return Revocation(id: id, version: version, reason: reason)
    }

    static func base64(_ raw: Any?) -> Data? {
        guard let text = raw as? String, let data = Data(base64Encoded: text),
              data.base64EncodedString() == text else { return nil }
        return data
    }

    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func strictInt(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              !CFNumberIsFloatType(number) else { return nil }
        return number as? Int
    }

    private static func dateString(_ raw: Any?) -> String? {
        let style = Date.ISO8601FormatStyle().year().month().day()
        // 解析器可能将不存在的日期顺延至下月，回写核对可同时排除非标准格式。
        guard let text = raw as? String, text.utf8.count == 10, !text.hasPrefix("0000"),
              let date = try? style.parse(text), style.format(date) == text else { return nil }
        return text
    }

    enum ValidationError: LocalizedError, Equatable {
        case tooLarge, invalidEnvelope, invalidSignature, invalidCatalog, duplicateID
        case invalidEntry, digestMismatch, invalidRevocation, conflictingRevocation

        var errorDescription: String? {
            switch self {
            case .tooLarge:
                return L10n.localized(zh: "社区目录不能超过 1 MiB。", en: "The community catalog exceeds 1 MiB.")
            case .invalidEnvelope:
                return L10n.localized(zh: "社区目录的签名文件格式不正确。", en: "Invalid signed catalog format.")
            case .invalidSignature:
                return L10n.localized(zh: "无法验证社区目录签名。", en: "The community catalog signature could not be verified.")
            case .invalidCatalog:
                return L10n.localized(zh: "社区目录的格式或版本无效。", en: "Invalid community catalog format or version.")
            case .duplicateID:
                return L10n.localized(zh: "社区目录包含重复的作品 ID。", en: "The community catalog contains duplicate work IDs.")
            case .invalidEntry:
                return L10n.localized(zh: "社区作品的清单、大小或日期无效。", en: "Invalid community work manifest, size, or date.")
            case .digestMismatch:
                return L10n.localized(zh: "社区作品与目录中的 SHA-256 摘要不匹配。", en: "A work does not match its catalog SHA-256 digest.")
            case .invalidRevocation:
                return L10n.localized(zh: "社区目录的撤回记录无效。", en: "Invalid community catalog revocation.")
            case .conflictingRevocation:
                return L10n.localized(zh: "同一版本被重复撤回或同时上架。", en: "A revoked version is listed twice or still available.")
            }
        }
    }
}
