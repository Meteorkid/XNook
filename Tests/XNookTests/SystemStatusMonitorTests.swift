import XCTest
@testable import XNook

@MainActor
final class SystemStatusMonitorTests: XCTestCase {
    private actor Recorder {
        var requests: [Set<PanelSystemMetric>] = []
        func sample(_ selection: Set<PanelSystemMetric>) -> MacSystemReading {
            requests.append(selection)
            return MacSystemReading(cpuPercent: selection.contains(.cpu) ? 42 : nil,
                                    batteryPercent: selection.contains(.battery) ? 75 : nil)
        }
    }

    private func waitFor(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !ready(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ready())
    }

    func testSubscribersShareOneProbeAndLastRemovalReleasesReadings() async throws {
        var probes = 0
        let recorder = Recorder()
        let monitor = SystemStatusMonitor {
            probes += 1
            return { await recorder.sample($0) }
        }
        let pill = UUID(), preview = UUID(), card = UUID()
        XCTAssertEqual(probes, 0)
        monitor.set(pill, metric: .battery)
        monitor.set(preview, metric: .battery)
        try await waitFor { monitor.ready.contains(.battery) }
        XCTAssertEqual(probes, 1)
        XCTAssertEqual(monitor.reading.batteryPercent, 75)
        monitor.set(pill, metric: nil)
        XCTAssertEqual(probes, 1)
        monitor.set(card, metric: .cpu)
        try await waitFor { monitor.ready.contains(.cpu) }
        let requests = await recorder.requests
        XCTAssertEqual(requests, [[.battery], [.battery, .cpu], [.battery, .cpu]])
        XCTAssertEqual(monitor.reading.cpuPercent, 42)
        monitor.set(card, metric: nil)
        XCTAssertEqual(monitor.ready, [.battery])
        monitor.set(preview, metric: nil)
        XCTAssertTrue(monitor.ready.isEmpty)
        XCTAssertEqual(monitor.reading, MacSystemReading())
        try await Task.sleep(for: .milliseconds(100))
        let after = await recorder.requests
        XCTAssertEqual(after, requests, "布局中途取消的任务不能继续采样")
    }

    func testLastRequestCancelsAPendingReadingEvenWhenProbeIgnoresCancellation() async throws {
        let started = expectation(description: "reading started")
        let finished = expectation(description: "reading returned")
        let monitor = SystemStatusMonitor {
            return { _ in
                started.fulfill()
                try? await Task.sleep(for: .seconds(2))
                finished.fulfill()
                return MacSystemReading(batteryPercent: 75)
            }
        }
        let id = UUID()
        monitor.set(id, metric: .battery)
        await fulfillment(of: [started], timeout: 1)
        monitor.set(id, metric: nil)
        await fulfillment(of: [finished], timeout: 1)
        await Task.yield()
        XCTAssertTrue(monitor.ready.isEmpty)
        XCTAssertEqual(monitor.reading, MacSystemReading())
    }

    func testNewViewWaitsForNewBaselineAfterBeingHidden() async throws {
        let recorder = Recorder()
        let monitor = SystemStatusMonitor { { await recorder.sample($0) } }
        let id = UUID()
        monitor.set(id, metric: .cpu)
        try await waitFor { monitor.ready.contains(.cpu) }
        monitor.set(id, metric: nil)
        monitor.set(id, metric: .cpu)
        XCTAssertFalse(monitor.ready.contains(.cpu))
        XCTAssertNil(monitor.reading.cpuPercent)
        monitor.set(id, metric: nil)
    }
}
