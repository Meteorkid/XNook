import Observation
import SwiftUI

/// 同一时刻所有可见卡片共用一次采样。最后一个视图离开时销毁基线，休眠不计入下次速率。
@MainActor @Observable
final class SystemStatusMonitor {
    static let shared = SystemStatusMonitor()
    typealias Sample = @Sendable (Set<PanelSystemMetric>) async -> MacSystemReading
    typealias ProbeFactory = () -> Sample
    @ObservationIgnored private let makeProbe: ProbeFactory
    @ObservationIgnored private var requests: [UUID: PanelSystemMetric] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    private(set) var reading = MacSystemReading()
    private(set) var ready = Set<PanelSystemMetric>()

    nonisolated private static func liveProbe() -> Sample {
        let probe = MacSystemProbe()
        return { metrics in await probe.sample(metrics) }
    }

    init(makeProbe: @escaping ProbeFactory = SystemStatusMonitor.liveProbe) {
        self.makeProbe = makeProbe
    }

    deinit { task?.cancel() }

    func set(_ id: UUID, metric: PanelSystemMetric?) {
        guard requests[id] != metric else { return }
        let previous = Set(requests.values)
        requests[id] = metric
        let selected = Set(requests.values)
        guard selected != previous else { return }
        task?.cancel()
        task = nil
        ready.formIntersection(selected)
        guard !selected.isEmpty else {
            reading = MacSystemReading()
            return
        }
        let sample = makeProbe()
        task = Task(priority: .utility) { [weak self] in
            // 等待本轮布局内的其他卡片登记，避免每张卡片都读取一次系统。
            await Task.yield()
            let rates = selected.intersection([.cpu, .network])
            var first = true
            while !Task.isCancelled {
                let value = await sample(selected)
                guard !Task.isCancelled, self != nil else { return }
                self?.publish(value, metrics: selected, warmingUp: first ? rates : [])
                let delay: Duration = first && !rates.isEmpty ? .milliseconds(650)
                    : .seconds(selected == [.battery] ? 30 : 2)
                first = false
                do { try await Task.sleep(for: delay) } catch { return }
            }
        }
    }

    private func publish(_ value: MacSystemReading, metrics: Set<PanelSystemMetric>, warmingUp: Set<PanelSystemMetric>) {
        var next = value
        // 增减其他卡片时沿用已有速率，等新基线形成再替换。
        if warmingUp.contains(.cpu), ready.contains(.cpu) { next.cpuPercent = reading.cpuPercent }
        if warmingUp.contains(.network), ready.contains(.network) {
            next.downloadBytesPerSecond = reading.downloadBytesPerSecond
            next.uploadBytesPerSecond = reading.uploadBytesPerSecond
        }
        if reading != next { reading = next }
        let available = metrics.subtracting(warmingUp)
        if !available.isSubset(of: ready) { ready.formUnion(available) }
    }
}

@MainActor
struct LiveSystemStatus: View {
    let metric: PanelSystemMetric
    let active: Bool
    let compact: Bool
    var pinned = false
    var monitor = SystemStatusMonitor.shared
    @State private var token = UUID()
    @State private var inViewport = false

    var body: some View {
        let visible = active && inViewport
        SystemStatusFace(metric: metric, reading: visible ? monitor.reading : MacSystemReading(),
                         compact: compact, pinned: pinned, loading: !visible || !monitor.ready.contains(metric))
            .onGeometryChange(for: Bool.self) { proxy in
                guard let bounds = proxy.bounds(of: .scrollView) else { return true }
                return bounds.intersects(CGRect(origin: .zero, size: proxy.size))
            } action: { inViewport = $0 }
            .onChange(of: visible ? metric : nil, initial: true) { _, requested in
                monitor.set(token, metric: requested)
            }
            .onDisappear { monitor.set(token, metric: nil) }
    }
}
