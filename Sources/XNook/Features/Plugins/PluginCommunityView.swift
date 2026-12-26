import SwiftUI

extension PluginCommunityFeed {
    func subtitle(for item: PanelPluginCatalogEntry) -> String {
        guard let record = entry(item.id) else { return item.manifest.displaySummary }
        guard item.origin == origin else {
            return L10n.localized(zh: "已安装其他来源的同 ID 作品，保留本机版本。",
                                  en: "Another source uses this ID. Your copy is preserved.")
        }
        return L10n.localized(zh: "上架 \(record.publishedOn)  ·  更新 \(record.updatedOn)",
                              en: "Published \(record.publishedOn)  ·  Updated \(record.updatedOn)")
    }

    func detailNote(for item: PanelPluginCatalogEntry, installed: InstalledPanelPlugin?) -> String? {
        guard case .community(let key) = item.origin else { return nil }
        if installed?.withdrawn == true {
            let reason = origin == item.origin ? catalog?.revoked.first {
                $0.id == item.id && $0.version == item.manifest.version
            }?.reason : nil
            return [PanelPluginError.withdrawn.localizedDescription, reason].compactMap { $0 }.joined(separator: " ")
        }
        guard item.origin == origin, let source else {
            return L10n.localized(zh: "来源已断开，本机版本已保留。", en: "Source disconnected. This copy is retained.")
        }
        guard catalog != nil else { return nil }
        guard entry(item.id) != nil else {
            return L10n.localized(zh: "此作品已下架，仍可使用本机版本。", en: "No longer listed. Your local copy remains available.")
        }
        return [source.url.host, String(key.prefix(10)), subtitle(for: item)].compactMap { $0 }.joined(separator: " · ")
    }
}

struct PluginCommunityBar: View {
    @Bindable var session: PanelPluginSession
    let store: PanelPluginStore
    private var feed: PluginCommunityFeed { session.community }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                if feed.busy { ProgressView().controlSize(.small) }
                if let source = feed.source {
                    Label(source.url.host ?? "", systemImage: "checkmark.seal")
                        .font(.caption).lineLimit(1).truncationMode(.middle)
                        .help(source.url.absoluteString)
                    Spacer(minLength: 2)
                    Picker(L10n.localized(zh: "排序", en: "Sort"), selection: $session.sortByUpdate) {
                        Text(L10n.localized(zh: "新上架", en: "Newest")).tag(false)
                        Text(L10n.localized(zh: "最近更新", en: "Updated")).tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                    Button {
                        Task { await feed.refresh(source, in: store) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(L10n.localized(zh: "刷新社区目录", en: "Refresh catalog"))
                    .help(L10n.localized(zh: "刷新社区目录", en: "Refresh catalog"))
                    .disabled(feed.busy)
                    .accessibilityIdentifier("pluginCommunityRefresh")
                } else {
                    Label(L10n.localized(zh: "未订阅 · 以下为示例，官方插件见「发现」", en: "Bundled samples · Official plug-ins are in Discover"),
                          systemImage: "shippingbox")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                Button(feed.configured ? L10n.localized(zh: "管理订阅", en: "Manage")
                                        : L10n.localized(zh: "添加订阅…", en: "Subscribe…")) {
                    session.showingSubscription = true
                }
                .disabled(feed.busy)
                .accessibilityIdentifier("pluginCommunitySource")
            }
            if let failure = feed.failure {
                Text(failure).font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("pluginCommunityFailure")
            }
        }
        .expandedPanelDebugFrame(id: "pluginCommunityBar")
    }
}

struct PluginCommunitySettings: View {
    let feed: PluginCommunityFeed
    let store: PanelPluginStore
    let onBack: () -> Void
    @State private var address = ""
    @State private var publicKey = ""
    @State private var validation: String?
    @State private var removing = false
    @State private var connection: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(action: onBack) { Label(L10n.back, systemImage: "chevron.left") }
                    .buttonStyle(.plain)
                    .disabled(feed.busy)
                Text(L10n.localized(zh: "社区订阅", en: "Community Subscription")).font(.headline)
                Spacer()
                if feed.busy { ProgressView().controlSize(.small) }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if feed.configured {
                        if let source = feed.source {
                            Group {
                                Text(source.url.absoluteString).textSelection(.enabled)
                                Text(L10n.localized(zh: "发布者公钥指纹", en: "Publisher key fingerprint")).font(.caption)
                                Text(source.identity).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                if let current = feed.catalog, let date = feed.checkedAt {
                                    Text(L10n.localized(zh: "修订 \(current.revision) · \(current.entries.count) 个作品 · \(current.revoked.count) 个撤回版本",
                                                        en: "Revision \(current.revision) · \(current.entries.count) works · \(current.revoked.count) withdrawn versions"))
                                    Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text(L10n.localized(zh: "取消订阅会清除目录缓存。已添加的作品和个人设置保留，但不会再收到该来源的更新与撤回信息。",
                                            en: "Disconnecting clears the catalog. Installed works and settings stay on this Mac, but new updates and withdrawals will no longer arrive."))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.localized(zh: "向你信任的维护者获取目录地址，另行核对发布者公钥。", en: "Get the catalog URL from a trusted maintainer. Verify the public key separately."))
                            .font(.body.weight(.medium))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.localized(zh: "HTTPS 目录地址", en: "HTTPS catalog URL"))
                            TextField(L10n.localized(zh: "粘贴目录文件的完整地址", en: "Paste the full catalog URL"), text: $address)
                                .accessibilityIdentifier("pluginSourceURL")
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.localized(zh: "Ed25519 公钥（Base64）", en: "Ed25519 public key (Base64)"))
                            TextField(L10n.localized(zh: "请勿输入私钥或激活码", en: "Never enter a private key or license code"), text: $publicKey)
                                .accessibilityIdentifier("pluginSourceKey")
                        }
                        Text(L10n.localized(zh: "只在订阅和手动刷新时联网。目录通过验证后可离线浏览，添加或更新作品仍需你确认。",
                                            en: "Connects only on subscription and manual refresh. Browse verified works offline and review each install or update."))
                            .foregroundStyle(.secondary)
                    }
                    if let issue = validation ?? feed.failure {
                        Text(issue).foregroundStyle(.red).accessibilityIdentifier("pluginSourceError")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textFieldStyle(.roundedBorder)
                .disabled(feed.busy)
            }
            HStack {
                if feed.configured {
                    Button(L10n.localized(zh: "取消订阅…", en: "Disconnect…"), role: .destructive) { removing = true }
                        .disabled(feed.busy)
                }
                Spacer()
                if feed.busy {
                    Button(L10n.localized(zh: "取消", en: "Cancel")) { connection?.cancel() }
                        .disabled(connection == nil)
                } else if !feed.configured {
                    Button(L10n.localized(zh: "验证并订阅", en: "Verify & Subscribe"), action: subscribe)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("pluginSourceSubmit")
                }
            }
        }
        .padding(16)
        .expandedPanelDebugFrame(id: "pluginSourceForm")
        .onDisappear { connection?.cancel() }
        .alert(L10n.localized(zh: "取消这个社区订阅？", en: "Disconnect this catalog?"), isPresented: $removing) {
            Button(L10n.localized(zh: "保留", en: "Keep"), role: .cancel) {}
            Button(L10n.localized(zh: "取消订阅", en: "Disconnect"), role: .destructive) {
                do { try feed.disconnect(in: store); onBack() } catch { validation = error.localizedDescription }
            }
        }
    }

    private func subscribe() {
        do {
            let target = try PluginCommunitySource(address: address, encodedKey: publicKey)
            validation = nil
            connection = Task {
                await feed.refresh(target, in: store)
                connection = nil
                if !Task.isCancelled && feed.source == target && feed.failure == nil { onBack() }
            }
        } catch { validation = error.localizedDescription }
    }
}
