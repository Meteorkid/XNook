import Foundation
import Observation

/// 只保留每个 ID 的最后一条上架记录和撤回的版本号。下架、缓存丢失都不能重置订阅历史。
private struct PluginCatalogHistory: Codable, Sendable {
    struct Listing: Codable, Sendable {
        let kind: PanelPluginKind
        let version: PanelPluginVersion
        let sha256: String
        let publishedOn: String
        let updatedOn: String
    }

    var works: [String: Listing] = [:]

    mutating func accept(_ catalog: PluginCommunityCatalog) throws {
        for entry in catalog.entries {
            let work = entry.manifest
            if let old = works[work.id.rawValue] {
                guard old.kind == work.kind, old.publishedOn == entry.publishedOn,
                      old.updatedOn <= entry.updatedOn, old.version <= work.version,
                      old.version != work.version || old.sha256 == entry.sha256 else {
                    throw PluginSubscriptionError.conflict
                }
            }
            works[work.id.rawValue] = Listing(kind: work.kind, version: work.version, sha256: entry.sha256,
                                               publishedOn: entry.publishedOn, updatedOn: entry.updatedOn)
        }
    }
}

private struct Subscription: Codable, Sendable {
    let source: PluginCommunitySource
    let revision: Int
    let digest: String
    let checkedAt: Date
    let cacheID: UUID
    let policy: PluginCommunityCatalog.WithdrawalPolicy
    private(set) var history: PluginCatalogHistory

    init(source: PluginCommunitySource, data: Data, catalog: PluginCommunityCatalog, previous: Self?) throws {
        self.source = source
        revision = catalog.revision
        digest = PluginCommunityCatalog.sha256(of: data)
        checkedAt = .now
        cacheID = UUID()
        policy = .init(publisher: source.identity, releases: Set(catalog.revoked.map(\.release)))
        if let previous {
            guard revision >= previous.revision else { throw PluginSubscriptionError.outdated }
            guard previous.policy.releases.isSubset(of: policy.releases),
                  revision > previous.revision || digest == previous.digest else {
                throw PluginSubscriptionError.conflict
            }
        }
        history = previous?.history ?? PluginCatalogHistory()
        try history.accept(catalog)
    }
}

enum PluginSubscriptionError: LocalizedError {
    case outdated, conflict, changed, invalidCache, unavailable, offline
    var errorDescription: String? {
        switch self {
        case .outdated: return L10n.localized(zh: "目录修订号早于本机记录，已保留原目录。", en: "The catalog is older than your copy.")
        case .conflict: return L10n.localized(zh: "目录与历史版本有冲突，已保留原目录。", en: "Catalog history conflicts with your copy.")
        case .changed: return L10n.localized(zh: "目录或订阅已改变，请重新预览。", en: "The subscription changed. Preview the work again.")
        case .invalidCache: return L10n.localized(zh: "缓存校验失败，请刷新目录。", en: "Cached data could not be verified. Refresh the catalog.")
        case .unavailable: return L10n.localized(zh: "无法读取订阅配置，原始记录已保留。", en: "The subscription is unreadable. Its data was preserved.")
        case .offline: return L10n.localized(zh: "暂时无法获取目录，请检查网络和地址。", en: "Cannot reach the catalog. Check your connection and URL.")
        }
    }
}

@MainActor @Observable
final class PluginCommunityFeed {
    typealias Fetch = @Sendable (PluginCommunitySource) async throws -> Data
    typealias WriteCache = @Sendable (PluginCommunityCache, PluginCommunitySource, Data) async throws -> Void

    static let storageKey = PluginCommunityCatalog.WithdrawalPolicy.storageKey
    static let shared = PluginCommunityFeed(defaults: .standard, cache: PluginCommunityCache(directory:
        URL.applicationSupportDirectory.appendingPathComponent("XNook/PluginCommunity", isDirectory: true)))

    private let defaults: UserDefaults
    private let cache: PluginCommunityCache
    private let fetch: Fetch
    private let writeCache: WriteCache
    private var receipt: Data?
    private var subscription: Subscription?
    private(set) var catalog: PluginCommunityCatalog?
    private(set) var busy = false
    private(set) var failure: String?
    private(set) var restored = false

    var source: PluginCommunitySource? { subscription?.source }
    var activeCache: PluginCommunityCache? { subscription.map { cache.snapshot($0.cacheID) } }
    var checkedAt: Date? { subscription?.checkedAt }
    var origin: PanelPluginOrigin? { source.map { .community($0.identity) } }
    var configured: Bool { defaults.object(forKey: Self.storageKey) != nil }
    private var byID: [PanelPluginWorkID: PluginCommunityCatalog.Entry] = [:]

    func entry(_ id: PanelPluginWorkID) -> PluginCommunityCatalog.Entry? { byID[id] }

    func update(for installed: InstalledPanelPlugin?) -> PanelPluginManifest? {
        guard let installed, origin == installed.origin, let available = entry(installed.id)?.manifest,
              available.version > installed.version, available.kind == installed.kind else { return nil }
        return available
    }

    private func present(_ verified: PluginCommunityCatalog?) {
        catalog = verified
        byID = Dictionary(uniqueKeysWithValues: (verified?.entries ?? []).map { ($0.manifest.id, $0) })
    }

    init(defaults: UserDefaults, cache: PluginCommunityCache,
         fetch: @escaping Fetch = { try await PluginCommunityTransport.fetch($0) },
         writeCache: @escaping WriteCache = { try $0.write(source: $1, data: $2) }) {
        self.defaults = defaults
        self.cache = cache
        self.fetch = fetch
        self.writeCache = writeCache
    }

    func restore(in store: PanelPluginStore) async {
        guard !busy, !restored else { return }
        busy = true
        defer { restored = true; busy = false }
        guard configured else { return }
        do {
            receipt = defaults.data(forKey: Self.storageKey)
            guard let receipt, receipt.count <= PluginCommunityCatalog.maximumBytes,
                  let record = try? JSONDecoder().decode(Subscription.self, from: receipt) else {
                throw PluginSubscriptionError.unavailable
            }
            subscription = record
            let cache = cache.snapshot(record.cacheID)
            let saved = try await Task.detached(priority: .utility) {
                guard let pair = try cache.read(), pair.source == record.source,
                      PluginCommunityCatalog.sha256(of: pair.data) == record.digest else {
                    throw PluginSubscriptionError.invalidCache
                }
                return try PluginCommunityCatalog.verify(pair.data, publicKey: record.source.publicKey)
            }.value
            guard saved.revision == record.revision, receiptIsCurrent else {
                throw PluginSubscriptionError.invalidCache
            }
            if !saved.revoked.isEmpty { try store.persistWithdrawals() }
            present(saved)
        } catch { failure = error.localizedDescription }
    }

    /// 仅由用户点击订阅或刷新发起，普通展开小岛不会请求目录。
    func refresh(_ target: PluginCommunitySource, in store: PanelPluginStore) async {
        guard !busy else { return }
        if !restored { await restore(in: store) }
        guard !busy, !configured || source == target else {
            failure = PluginSubscriptionError.changed.localizedDescription
            return
        }
        busy = true
        failure = nil
        let original = subscription
        defer { busy = false }
        do {
            let bytes = try await fetch(target)
            try Task.checkCancellation()
            let (incoming, record, encoded) = try await Task.detached(priority: .userInitiated) {
                let next = try PluginCommunityCatalog.verify(bytes, publicKey: target.publicKey)
                let record = try Subscription(source: target, data: bytes, catalog: next, previous: original)
                let encoded = try JSONEncoder().encode(record)
                guard encoded.count <= PluginCommunityCatalog.maximumBytes else {
                    throw PluginCommunityCatalog.ValidationError.tooLarge
                }
                return (next, record, encoded)
            }.value
            try Task.checkCancellation()
            guard receiptIsCurrent else { throw PluginSubscriptionError.changed }
            // 新缓存独立写入，确认偏好指向它后才能淘汰上一次的离线副本。
            let previous = activeCache
            let pending = cache.snapshot(record.cacheID)
            defer { if subscription?.cacheID != record.cacheID { try? pending.clear() } }
            try await writeCache(pending, target, bytes)
            try Task.checkCancellation()
            guard receiptIsCurrent else { throw PluginSubscriptionError.changed }
            defaults.set(encoded, forKey: Self.storageKey)
            guard defaults.data(forKey: Self.storageKey) == encoded else { throw PanelPluginError.writeFailed }
            receipt = encoded
            subscription = record
            try? previous?.clear()
            present(incoming)
            if !incoming.revoked.isEmpty { try store.persistWithdrawals() }
        } catch is CancellationError {
            return
        } catch let error as URLError {
            if error.code != .cancelled { failure = PluginSubscriptionError.offline.localizedDescription }
        } catch { failure = error.localizedDescription }
    }

    func disconnect(in store: PanelPluginStore) throws {
        // 损坏的非 Data 偏好仍须允许用户手动取消，不能清掉其他窗口后写入的有效记录。
        let unreadable = restored && receipt == nil && defaults.data(forKey: Self.storageKey) == nil
        guard !busy, receiptIsCurrent || unreadable else { throw PluginSubscriptionError.changed }
        if subscription?.policy.releases.isEmpty == false { try store.persistWithdrawals() }
        let previous = activeCache
        defaults.removeObject(forKey: Self.storageKey)
        guard !configured else { throw PanelPluginError.writeFailed }
        receipt = nil
        subscription = nil
        present(nil)
        failure = nil
        restored = true
        try previous?.clear()
    }

    func isCurrent(_ preview: PanelPluginImportPreview) -> Bool {
        guard case .community = preview.origin else { return true }
        return !busy && origin == preview.origin && receiptIsCurrent
            && entry(preview.manifest.id)?.manifest == preview.manifest
    }

    private var receiptIsCurrent: Bool {
        if let receipt { return defaults.data(forKey: Self.storageKey) == receipt }
        return !configured
    }
}
