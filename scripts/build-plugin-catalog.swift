import CryptoKit
import Darwin
import Foundation

/// 从仓库根目录按 docs/plugin-catalog-format.md 编译，直接复用客户端校验规则。
@main
struct PluginCatalogTool {
    private typealias Catalog = PluginCommunityCatalog
    private typealias Object = [String: Any]
    private typealias SigningKey = Curve25519.Signing.PrivateKey

    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("目录工具运行失败，\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func run(_ args: [String]) throws {
        switch (args.first, args.count) {
        case ("build", 3):
            let payload = try build(from: URL(fileURLWithPath: args[1]))
            try payload.write(to: URL(fileURLWithPath: args[2]), options: .withoutOverwriting)
        case ("demo", 3):
            let key = SigningKey()
            try sign(input: args[1], output: args[2], key: key)
            print(key.publicKey.rawRepresentation.base64EncodedString())
        case ("sign", 4):
            guard let bytes = Catalog.base64(ProcessInfo.processInfo.environment["XNOOK_CATALOG_SIGNING_KEY"]),
                  bytes.count == 32,
                  let key = try? SigningKey(rawRepresentation: bytes) else {
                throw Failure("请通过 XNOOK_CATALOG_SIGNING_KEY 提供 Base64 编码的 32 字节 Ed25519 私钥。")
            }
            guard key.publicKey.rawRepresentation == (try publicKey(args[3])) else {
                throw Failure("签名密钥与预置公钥不匹配。")
            }
            try sign(input: args[1], output: args[2], key: key)
        case ("verify", 3):
            let data = try read(URL(fileURLWithPath: args[1]))
            let checked = try Catalog.verify(data, publicKey: publicKey(args[2]))
            print("验签通过，修订号 \(checked.revision)，上架 \(checked.entries.count) 项，撤回 \(checked.revoked.count) 项。")
        default:
            throw Failure("""
            用法
              build <本地索引> <输出 payload>
              demo <payload> <输出测试信封>
              sign <payload> <输出信封> <预置公钥 Base64>
              verify <信封> <预置公钥 Base64>
            """)
        }
    }

    private static func publicKey(_ text: String) throws -> Data {
        guard let bytes = Catalog.base64(text), bytes.count == 32, bytes.contains(where: { $0 != 0 }) else {
            throw Failure("请提供 Base64 编码的 32 字节 Ed25519 公钥。")
        }
        return bytes
    }

    private static func read(_ url: URL, limit: Int = Catalog.maximumBytes) throws -> Data {
        let fd = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        }
        guard fd >= 0 else { throw Failure("无法打开本地文件 \(url.lastPathComponent)。") }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= limit,
              let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: limit + 1),
              data.count == info.st_size else {
            throw Failure("请检查 \(url.lastPathComponent) 是否为不超过 \(limit) 字节的普通文件。")
        }
        return data
    }

    private static func build(from url: URL) throws -> Data {
        guard let source = try JSONSerialization.jsonObject(with: read(url)) as? Object,
              Set(source.keys) == ["revision", "entries", "revoked"],
              let revision = Catalog.strictInt(source["revision"]), revision > 0,
              let items = source["entries"] as? [Object], let revoked = source["revoked"] as? [Object] else {
            throw Failure("本地索引需要正整数 revision 和数组 entries、revoked。")
        }
        var total = 0
        let entries = try items.map { item -> Object in
            guard Set(item.keys) == ["id", "file", "publishedOn", "updatedOn"],
                  let file = item["file"] as? String, file.hasSuffix(".xnook-plugin.json"),
                  !file.contains("/"), !file.contains("\0"),
                  let published = item["publishedOn"] as? String, let updated = item["updatedOn"] as? String else {
                throw Failure("每项须指定作品 ID、同目录作品文件名、上架日期和更新日期。")
            }
            let bytes = try read(url.deletingLastPathComponent().appendingPathComponent(file), limit: PanelPluginManifest.maximumBytes)
            total += bytes.count
            guard total <= Catalog.maximumBytes else { throw Catalog.ValidationError.tooLarge }
            return ["manifest": bytes.base64EncodedString(), "sha256": Catalog.sha256(of: bytes),
                    "size": bytes.count, "publishedOn": published, "updatedOn": updated]
        }
        let payload: Object = ["formatVersion": 1, "revision": revision, "entries": entries, "revoked": revoked]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
        let catalog = try Catalog.decodePayload(data)
        for (item, entry) in zip(items, catalog.entries) {
            guard item["id"] as? String == entry.manifest.id.rawValue else {
                throw Failure("本地索引中的 ID 与作品 \(entry.manifest.id.rawValue) 不一致。")
            }
        }
        return data
    }

    private static func sign(input: String, output: String, key: SigningKey) throws {
        let payload = try read(URL(fileURLWithPath: input))
        _ = try Catalog.decodePayload(payload)
        let envelope = ["payload": payload.base64EncodedString(), "signature": try key.signature(for: payload).base64EncodedString()]
        let data = try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes])
        _ = try Catalog.verify(data, publicKey: key.publicKey.rawRepresentation)
        try data.write(to: URL(fileURLWithPath: output), options: .withoutOverwriting)
    }
}
