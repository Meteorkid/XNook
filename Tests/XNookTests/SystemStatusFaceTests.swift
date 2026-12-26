import SwiftUI
import XCTest
@testable import XNook

@MainActor
final class SystemStatusFaceTests: XCTestCase {
    private let sample = MacSystemReading(
        cpuPercent: 100, memoryUsedBytes: 96 << 30, memoryTotalBytes: 128 << 30,
        batteryPercent: 34, charging: false,
        downloadBytesPerSecond: 999_123_000, uploadBytesPerSecond: 999_234_000)

    func testSamplingAndMissingReadingsNeverShowZero() {
        for metric in PanelSystemMetric.allCases {
            XCTAssertEqual(SystemStatusDisplay(metric: metric, reading: sample, loading: true),
                           .message(L10n.localized(zh: "正在采样…", en: "Sampling…")))
            let missing = metric == .battery ? L10n.localized(zh: "电量不可用", en: "Battery unavailable")
                                             : L10n.localized(zh: "暂无数据", en: "No data")
            XCTAssertEqual(display(metric, MacSystemReading()), .message(missing))
        }
    }

    func testLevelsUsePhysicalMemoryAndDoNotGuessChargingState() {
        XCTAssertEqual(display(.cpu, sample), .level(percent: 100, detail: nil))
        XCTAssertEqual(display(.cpu, .init(cpuPercent: 0)), .level(percent: 0, detail: nil))
        XCTAssertEqual(display(.memory, sample), .level(percent: 75, detail: "96.0 / 128 GiB"))
        XCTAssertEqual(display(.battery, .init(batteryPercent: 34)), .level(percent: 34, detail: nil))
        XCTAssertEqual(display(.battery, sample),
                       .level(percent: 34, detail: L10n.localized(zh: "未充电", en: "Not charging")))
        XCTAssertEqual(display(.battery, .init(batteryPercent: 34, charging: true)),
                       .level(percent: 34, detail: L10n.localized(zh: "充电中", en: "Charging")))
    }

    func testInvalidReadingsAreUnavailable() {
        let invalid = MacSystemReading(cpuPercent: .nan, memoryUsedBytes: 0, memoryTotalBytes: 0,
                                       batteryPercent: 110, charging: true,
                                       downloadBytesPerSecond: -.infinity, uploadBytesPerSecond: -1)
        for metric in PanelSystemMetric.allCases {
            XCTAssertEqual(display(metric, invalid), display(metric, .init()))
        }
        XCTAssertEqual(display(.memory, .init(memoryUsedBytes: 3, memoryTotalBytes: 2)), display(.memory, .init()))
    }

    func testNetworkDirectionsKeepIndependentUnitsAndMissingValues() {
        XCTAssertEqual(display(.network, .init(downloadBytesPerSecond: 0)),
                       .network(download: "0 B/s", upload: "—"))
        XCTAssertEqual(display(.network, .init(downloadBytesPerSecond: 999_500, uploadBytesPerSecond: 7_500)),
                       .network(download: "1.0 MB/s", upload: "7.5 KB/s"))
        XCTAssertEqual(display(.network, .init(downloadBytesPerSecond: 0.2, uploadBytesPerSecond: 12_000_000_000)),
                       .network(download: "<1 B/s", upload: "12 GB/s"))
    }

    func testOffscreenFacesFitNarrowAndWideCardsAndPinnedLine() throws {
        guard ProcessInfo.processInfo.environment["XNOOK_RENDER_UI"] == "1" else {
            throw XCTSkip("使用 XNOOK_RENDER_UI=1 验证系统状态插件布局")
        }
        _ = NSApplication.shared
        for scheme in [ColorScheme.light, .dark] {
            for metric in PanelSystemMetric.allCases {
                for (width, compact, pinned) in [(112.0, true, true), (120.0, true, false),
                                                (120.0, false, false), (460.0, false, false)] {
                    for (reading, loading) in [(sample, false), (MacSystemReading(), false), (sample, true)] {
                        let face = SystemStatusFace(metric: metric, reading: reading, compact: compact,
                                                    pinned: pinned, loading: loading)
                        let renderer = ImageRenderer(content: face.environment(\.colorScheme, scheme))
                        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
                        let size = try XCTUnwrap(renderer.nsImage).size
                        XCTAssertGreaterThan(size.height, 0)
                        XCTAssertLessThanOrEqual(size.width, width + 0.5, metric.rawValue)
                        XCTAssertLessThanOrEqual(size.height, pinned ? 18.5 : 54.5, metric.rawValue)
                    }
                }
            }
        }
    }

    private func display(_ metric: PanelSystemMetric, _ reading: MacSystemReading) -> SystemStatusDisplay {
        SystemStatusDisplay(metric: metric, reading: reading, loading: false)
    }
}
