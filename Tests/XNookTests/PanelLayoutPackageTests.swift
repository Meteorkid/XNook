import XCTest
@testable import XNook

final class PanelLayoutPackageTests: XCTestCase {
    private var example: PanelLayoutPackage {
        PanelLayoutPackage(name: "早间记录", author: "Test Author", summary: "单独的分享简介",
                           revision: 2, configuration: PanelLayoutTemplate.focus.configuration)
    }

    func testBundledGalleryUsesShareFormatAndUniqueLayouts() throws {
        let packages = try PanelLayoutGallery.load()
        XCTAssertGreaterThanOrEqual(packages.count, 4)
        for package in packages {
            XCTAssertFalse(package.name.isEmpty)
            XCTAssertFalse(try XCTUnwrap(package.nameEN).isEmpty)
            XCTAssertFalse(try XCTUnwrap(package.summaryEN).isEmpty)
            XCTAssertEqual(try PanelLayoutPackage.decode(package.encoded()), package)
            XCTAssertFalse(PanelLayoutTemplate.allCases.contains { $0.configuration.signature == package.configuration.signature })
            XCTAssertEqual(package.configuration.fitsContent, true)
        }
    }

    func testDirectoryRejectsRepeatedOrInvalidRecords() throws {
        XCTAssertThrowsError(try PanelLayoutGallery.decode(JSONEncoder().encode([example, example])))
        XCTAssertThrowsError(try PanelLayoutGallery.decode(Data("[]".utf8)))
        XCTAssertThrowsError(try PanelLayoutGallery.decode(Data("[{}]".utf8)))
    }

    func testExampleShowsOnlyTheThreeMainModules() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("docs/examples/quiet-trio.xnook-layout.json")
        let package = try PanelLayoutPackage.read(from: url)
        XCTAssertEqual(package.configuration.visibleItems.map(\.id), [.media, .calendar, .tray])
        XCTAssertEqual(try PanelLayoutPackage.decode(package.encoded()), package)
    }

    func testShareHasOnlyPublicFieldsAndPreservesFixedAndLegacySizes() throws {
        var manual = PanelLayoutTemplate.focus.configuration
        manual.resize(.notes, columns: 6, rows: 8)
        for layout in [manual, .factoryDefault, PanelLayoutTemplate.focus.configuration] {
            let file = PanelLayoutPackage(name: "Daily", configuration: layout)
            let data = try file.encoded()
            XCTAssertEqual(try PanelLayoutPackage.decode(data), file)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(object.keys), ["name", "summary", "author", "revision", "format", "version", "configuration"])
            let configuration = try XCTUnwrap(object["configuration"] as? [String: Any])
            let items = try XCTUnwrap(configuration["items"] as? [[String: Any]])
            XCTAssertEqual(items.count, 6)
            for item in items {
                XCTAssertEqual(Set(item.keys), ["id", "column", "columns", "row", "rows", "isVisible"])
            }
        }
    }

    func testUnexpectedFieldsAndUnsupportedVersionsDoNotSlipThroughCodable() throws {
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: example.encoded()) as? [String: Any])
        func reject(_ object: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try PanelLayoutPackage.decode(data))
        }
        for (key, value) in ["version": 2, "format": "other", "command": "unused", "revision": 0] as [String: Any] {
            var modified = original
            modified[key] = value
            try reject(modified)
        }
        var modified = original
        var layout = try XCTUnwrap(original["configuration"] as? [String: Any])
        layout["notes"] = ["private"]
        modified["configuration"] = layout
        try reject(modified)
        layout.removeValue(forKey: "notes")
        var items = try XCTUnwrap(layout["items"] as? [[String: Any]])
        items[0]["url"] = "unused"
        layout["items"] = items
        modified["configuration"] = layout
        try reject(modified)
        items[0].removeValue(forKey: "url")
        items[0]["id"] = "unsupported"
        layout["items"] = items
        modified["configuration"] = layout
        try reject(modified)
        try reject(layout)
        XCTAssertThrowsError(try PanelLayoutPackage.decode(Data("not JSON".utf8)))
    }

    func testInvalidPlacementIsRejectedWithoutNormalizing() throws {
        var layout = example.configuration
        func reject(_ invalid: PanelLayoutConfiguration) throws {
            let package = PanelLayoutPackage(name: "X", configuration: invalid)
            XCTAssertThrowsError(try package.encoded())
            let bytes = try JSONEncoder().encode(package)
            XCTAssertThrowsError(try PanelLayoutPackage.decode(bytes))
        }
        layout.version = 99
        try reject(layout)
        layout = example.configuration
        layout.items[0].row = .max
        try reject(layout)
        layout = example.configuration
        layout.items[0].isVisible = true
        try reject(layout)
        layout = example.configuration
        layout.items[0].id = .notes
        try reject(layout)
        layout.items.removeLast()
        try reject(layout)
    }

    func testMetadataAndFileLimits() throws {
        var value = example
        value.name = String(repeating: "一", count: 40)
        value.summary = String(repeating: "a", count: 140)
        value.revision = 9999
        XCTAssertNoThrow(try value.encoded())
        value.name.append("x")
        XCTAssertThrowsError(try value.encoded())
        value = example
        value.author = "A\nB"
        XCTAssertThrowsError(try value.encoded())
        value = example
        value.nameEN = " "
        XCTAssertThrowsError(try value.encoded())
        value = example
        value.summary = String(repeating: "a", count: 141)
        XCTAssertThrowsError(try value.encoded())
        value = example
        value.revision = 10000
        XCTAssertThrowsError(try value.encoded())
        let oversized = Data(repeating: 32, count: PanelLayoutPackage.maximumBytes + 1)
        XCTAssertThrowsError(try PanelLayoutPackage.decode(oversized)) {
            XCTAssertEqual($0 as? LayoutPackageError, .tooLarge)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try oversized.write(to: url)
        XCTAssertThrowsError(try PanelLayoutPackage.read(from: url)) {
            XCTAssertEqual($0 as? LayoutPackageError, .tooLarge)
        }
        XCTAssertThrowsError(try PanelLayoutPackage.read(from: url.deletingLastPathComponent()))
        XCTAssertThrowsError(try PanelLayoutPackage.read(from: XCTUnwrap(URL(string: "https://example.invalid/layout.json"))))
    }
}
