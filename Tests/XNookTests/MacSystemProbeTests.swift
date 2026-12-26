import IOKit.ps
import XCTest
@testable import XNook

final class MacSystemProbeTests: XCTestCase {
    private typealias Counters = MacSystemProbe.Counters
    private let start = ContinuousClock.now
    private var baseline: Counters {
        Counters(time: start, cpu: (100, 80, 500, 10), network: [
            "en0": .init(index: 1, received: 900, sent: 100),
            "en1": .init(index: 2, received: 500, sent: 200)
        ])
    }

    func testRequestedMetricsStartWithoutRatesAndDroppingThemClearsHistory() async {
        let probe = MacSystemProbe()
        let first = await probe.sample([.cpu, .network])
        let empty = await probe.sample([])
        let restarted = await probe.sample([.cpu, .network])
        XCTAssertEqual(first, MacSystemReading())
        XCTAssertEqual(empty, MacSystemReading())
        XCTAssertEqual(restarted, MacSystemReading())
    }

    func testBusyTicksAndCombinedRatesUseActualElapsedTime() {
        let next = Counters(time: start + .milliseconds(1_500), cpu: (110, 85, 560, 15), network: [
            "en1": .init(index: 2, received: 620, sent: 260),
            "en0": .init(index: 1, received: 1_080, sent: 130)
        ])
        XCTAssertEqual(next.difference(from: baseline),
                       MacSystemReading(cpuPercent: 25, downloadBytesPerSecond: 200, uploadBytesPerSecond: 60))
    }

    func testMissingStaleAndNonIncreasingSamplesDoNotYieldRates() {
        let empty = Counters(time: start - .seconds(1))
        XCTAssertEqual(baseline.difference(from: empty), MacSystemReading())
        var next = baseline
        next.cpu = (101, 85, 510, 10)
        for interval in [Duration.zero, .seconds(-1), .seconds(11)] {
            next.time = start + interval
            XCTAssertEqual(next.difference(from: baseline), MacSystemReading())
        }
        next = Counters(time: start + .seconds(1))
        XCTAssertEqual(next.difference(from: baseline), MacSystemReading())
    }

    func testResetCpuOrNoTicksKeepsRealZeroNetworkRate() {
        var next = baseline
        next.time += .seconds(1)
        let expected = MacSystemReading(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
        XCTAssertEqual(next.difference(from: baseline), expected)
        next.cpu = (99, 180, 600, 10)
        XCTAssertEqual(next.difference(from: baseline), expected)
    }

    func testNetworkDoesNotCountVpnLoopbackOrBridges() {
        XCTAssertTrue(MacSystemProbe.isNetworkInterface("en0"))
        XCTAssertTrue(MacSystemProbe.isNetworkInterface("en12"))
        for name in ["en", "enc0", "utun4", "tun0", "lo0", "bridge0", "awdl0"] {
            XCTAssertFalse(MacSystemProbe.isNetworkInterface(name), name)
        }
    }

    func testChangedOrResetInterfaceInvalidatesBothDirectionsOnly() {
        var next = baseline
        next.time += .seconds(1)
        next.cpu = (100, 80, 501, 10)
        next.network["en0"] = .init(index: 1, received: 2_000, sent: 3_000)
        let expected = MacSystemReading(cpuPercent: 0)
        next.network["en1"] = .init(index: 2, received: 499, sent: 201)
        XCTAssertEqual(next.difference(from: baseline), expected)
        next.network["en1"] = .init(index: 2, received: 501, sent: 199)
        XCTAssertEqual(next.difference(from: baseline), expected)
        next.network["en1"] = .init(index: 3, received: 501, sent: 201)
        XCTAssertEqual(next.difference(from: baseline), expected)
        next.network["en2"] = next.network.removeValue(forKey: "en1")
        XCTAssertEqual(next.difference(from: baseline), expected)
        next.network.removeValue(forKey: "en2")
        XCTAssertEqual(next.difference(from: baseline), expected)
    }

    func testPhysicalMemoryExcludesPurgeablePagesAndCountsCompressedStorageOnce() {
        var stats = vm_statistics64_data_t()
        stats.internal_page_count = 100
        stats.purgeable_count = 20
        stats.wire_count = 30
        stats.compressor_page_count = 10
        stats.total_uncompressed_pages_in_compressor = 50
        XCTAssertEqual(MacSystemProbe.usedMemory(stats, pageSize: 4096, total: 1_000_000), 120 * 4096)
        XCTAssertNil(MacSystemProbe.usedMemory(stats, pageSize: .max, total: .max))
        XCTAssertNil(MacSystemProbe.usedMemory(stats, pageSize: 0, total: 1_000_000))
        stats.purgeable_count = 101
        XCTAssertNil(MacSystemProbe.usedMemory(stats, pageSize: 4096, total: 1_000_000))
    }

    func testOnlyPresentHealthyInternalBatteriesWithValidCapacityAreReported() throws {
        let source: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 1500, kIOPSMaxCapacityKey: 4000
        ]
        let value = try XCTUnwrap(MacSystemProbe.battery(source))
        XCTAssertEqual(value.percent, 37.5)
        XCTAssertNil(value.charging)
        var charging = source
        charging[kIOPSIsChargingKey] = true
        charging[kIOPSCurrentCapacityKey] = 0
        XCTAssertEqual(MacSystemProbe.battery(charging)?.percent, 0)
        XCTAssertEqual(MacSystemProbe.battery(charging)?.charging, true)
        let invalid: [(String, Any)] = [
            (kIOPSTypeKey, kIOPSUPSType), (kIOPSIsPresentKey, false), (kIOPSInternalFailureKey, true),
            (kIOPSMaxCapacityKey, 0), (kIOPSCurrentCapacityKey, -1), (kIOPSCurrentCapacityKey, 4001)
        ]
        for (key, value) in invalid {
            var malformed = source
            malformed[key] = value
            XCTAssertNil(MacSystemProbe.battery(malformed), key)
        }
    }
}
