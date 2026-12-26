import SwiftUI

enum SystemStatusDisplay: Equatable {
    case message(String)
    case level(percent: Double, detail: String?)
    case network(download: String, upload: String)

    init(metric: PanelSystemMetric, reading: MacSystemReading, loading: Bool) {
        if loading {
            self = .message(L10n.localized(zh: "正在采样…", en: "Sampling…"))
            return
        }
        self = .message(L10n.localized(zh: "暂无数据", en: "No data"))
        switch metric {
        case .cpu:
            if let percent = reading.cpuPercent, (0...100).contains(percent) {
                self = .level(percent: percent, detail: nil)
            }
        case .memory:
            guard let used = reading.memoryUsedBytes, let total = reading.memoryTotalBytes,
                  total > 0, used <= total else { return }
            let gib = 1_073_741_824.0
            let detail = String(format: "%.1f / %.0f GiB", Double(used) / gib, Double(total) / gib)
            self = .level(percent: Double(used) / Double(total) * 100, detail: detail)
        case .battery:
            guard let percent = reading.batteryPercent, (0...100).contains(percent) else {
                self = .message(L10n.localized(zh: "电量不可用", en: "Battery unavailable"))
                return
            }
            let detail = reading.charging.map {
                $0 ? L10n.localized(zh: "充电中", en: "Charging") : L10n.localized(zh: "未充电", en: "Not charging")
            }
            self = .level(percent: percent, detail: detail)
        case .network:
            let down = Self.rate(reading.downloadBytesPerSecond)
            let up = Self.rate(reading.uploadBytesPerSecond)
            if down != nil || up != nil {
                self = .network(download: down ?? "—", upload: up ?? "—")
            }
        }
    }

    private static func rate(_ bytes: Double?) -> String? {
        guard var value = bytes, value.isFinite, value >= 0 else { return nil }
        if value > 0, value < 1 { return "<1 B/s" }
        // 进位后最多三位整数，常驻行可以同时展示上下行及各自单位。
        var unit = "B/s"
        for next in ["KB/s", "MB/s", "GB/s", "TB/s", "PB/s", "EB/s"] {
            guard value >= 999.5 else { break }
            value /= 1_000
            unit = next
        }
        guard value < 999.5 else { return nil }
        return String(format: value < 9.95 && unit != "B/s" ? "%.1f" : "%.0f", value) + " " + unit
    }
}

struct SystemStatusFace: View {
    let metric: PanelSystemMetric
    let reading: MacSystemReading
    let compact: Bool
    let pinned: Bool
    let loading: Bool

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            switch SystemStatusDisplay(metric: metric, reading: reading, loading: loading) {
            case .message(let message):
                if pinned {
                    pinnedValue(message)
                        .accessibilityLabel(metric.title + " " + message)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        heading
                        Text(message).font(.system(size: 14, weight: .medium)).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            case let .level(percent, detail):
                let value = "\(Int(percent.rounded()))%"
                if pinned {
                    pinnedValue(metric.title + " " + value)
                        .accessibilityValue(detail ?? "")
                } else {
                    level(value, percent: percent, detail: detail)
                }
            case let .network(download, upload):
                network(download: download, upload: upload)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        guard metric == .battery else { return metric.icon }
        guard !loading, let percent = reading.batteryPercent, (0...100).contains(percent) else { return "bolt" }
        if reading.charging == true { return "bolt.fill" }
        return "battery.\(Int((percent / 25).rounded()) * 25)percent"
    }

    private var icon: some View {
        Image(systemName: symbol)
            .foregroundStyle(IslandStyle.accent(for: scheme))
            .accessibilityHidden(true)
    }

    private var heading: some View {
        HStack(spacing: 4) {
            icon
            Text(metric.title).minimumScaleFactor(0.75)
        }
        .font(.system(size: 12, weight: .medium))
    }

    private func pinnedValue(_ value: String) -> some View {
        HStack(spacing: 4) {
            icon
            Text(value).minimumScaleFactor(0.8)
        }
        .font(.system(size: 10, weight: .medium))
    }

    private func level(_ value: String, percent: Double, detail: String?) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    heading.fixedSize()
                    Text(metric == .memory ? L10n.localized(zh: "内存", en: "RAM") : metric.title)
                        .font(.system(size: 11, weight: .medium)).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                if let detail {
                    Text(detail).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary).fixedSize()
                }
            }
            HStack(spacing: 8) {
                Text(value).font(.system(size: compact ? 19 : 22, weight: .semibold, design: .rounded))
                    .fixedSize()
                Canvas { context, size in
                    var bar = CGRect(origin: .zero, size: size)
                    context.fill(Capsule().path(in: bar), with: .color(.primary.opacity(0.12)))
                    bar.size.width *= percent / 100
                    context.fill(Capsule().path(in: bar), with: .color(IslandStyle.accent(for: scheme)))
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
    }

    private func network(download: String, upload: String) -> some View {
        let down = L10n.localized(zh: "下载", en: "Download")
        let up = L10n.localized(zh: "上传", en: "Upload")
        return Group {
            if pinned {
                Text("↓\(download)  ↑\(upload)")
                    .font(.system(size: 10, weight: .medium)).minimumScaleFactor(0.85)
            } else {
                HStack(spacing: 4) {
                    rateColumn(down, arrow: "arrow.down", value: download)
                    rateColumn(up, arrow: "arrow.up", value: upload)
                }
                .overlay { Divider().frame(height: 32) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(down) \(download), \(up) \(upload)")
    }

    private func rateColumn(_ label: String, arrow: String, value: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: arrow).foregroundStyle(IslandStyle.accent(for: scheme))
                Text(label).minimumScaleFactor(0.7)
            }
            .font(.system(size: 11, weight: .medium))
            Text(value).font(.system(size: compact ? 16 : 19, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.5)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
    }
}
