import CryptoKit
import Foundation
import Security

/// 发行包是自签名应用，不能仅凭证书名称或 Bundle ID 确认发布者。
public enum UpdatePackage {
    public static let identifier = "com.meteorkid.xnook"
    public static let maximumBytes: Int64 = 256 * 1024 * 1024
    // X Nook 正式发行证书 DER 的 SHA-256。与 1.6.8、2.0.0 在用身份一致。
    private static let publisher = "bc2cf34c02d731ed9c2cd5447e831af0e272cfa2ad3a2d6f3ef3c6f5d3b58742"

    public static func checkImage(_ image: URL, expectedHash: String) throws {
        let file = try FileHandle(forReadingFrom: image)
        defer { try? file.close() }
        var sha = SHA256()
        var count: Int64 = 0
        while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            count += Int64(chunk.count)
            guard count <= maximumBytes else { throw UpdateFailure.damagedDownload }
            sha.update(data: chunk)
        }
        guard count > 0, hex(sha.finalize()) == expectedHash else { throw UpdateFailure.damagedDownload }
    }

    public static func verify(_ app: URL, version: String) throws {
        guard app.resolvingSymlinksInPath().path == app.standardizedFileURL.path,
              app.lastPathComponent == "X Nook.app" else { throw UpdateFailure.invalidLocation }
        var code: SecStaticCode?
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let details = info as? [String: Any],
              details[kSecCodeInfoIdentifier as String] as? String == identifier,
              let flags = details[kSecCodeInfoFlags as String] as? NSNumber,
              SecCodeSignatureFlags(rawValue: flags.uint32Value).contains(.runtime),
              let chain = details[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let cert = chain.first,
              hex(SHA256.hash(data: SecCertificateCopyData(cert) as Data)) == publisher else {
            throw UpdateFailure.invalidSignature
        }

        // 路径交换后 Bundle 可能仍返回旧缓存，始终读取磁盘上的签名资源。
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == identifier,
              plist["CFBundleExecutable"] as? String == "X Nook",
              plist["CFBundleShortVersionString"] as? String == version,
              plist["CFBundleVersion"] as? String == version,
              plist["XNookBuildDirty"] as? Bool == false,
              let commit = plist["XNookBuildCommit"] as? String,
              commit.count == 40, commit.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw UpdateFailure.invalidVersion
        }
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
