import XCTest
@testable import XNook

@MainActor
final class PanelPluginTests: XCTestCase {
    private let suite = "XNookTests.Plugins.\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00 UTC
    private var clock: PanelPluginConfiguration { .dualClock(first: "Asia/Shanghai", second: "America/New_York") }
    private var project: PanelPluginConfiguration { .countdown(title: "Demo", deadline: now.addingTimeInterval(7200)) }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    func testAddingDoesNotTouchPanelAndDisablingPreservesSettings() throws {
        let layout = try JSONEncoder().encode(PanelLayoutTemplate.standard.configuration)
        defaults.set(layout, forKey: PanelLayoutStore.storageKey)
        let store = PanelPluginStore(defaults: defaults)
        XCTAssertTrue(store.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.save(project), expecting: store.library, now: now)
        XCTAssertEqual(store.library.installed.count, 2)
        XCTAssertNil(store.library.pinned)
        XCTAssertTrue(store.library.overview.isEmpty)
        XCTAssertTrue(store.library.overviewSignature.isEmpty)
        try store.perform(.overview(.dualClock, true), expecting: store.library)
        try store.perform(.overview(.countdown, true), expecting: store.library)
        XCTAssertEqual(store.library.overview.map(\.id), [.dualClock, .countdown])
        let signature = store.library.overviewSignature
        try store.perform(.pin(.dualClock, true), expecting: store.library)
        XCTAssertEqual(store.library.pinned, clock)
        try store.perform(.pin(.countdown, true), expecting: store.library)
        XCTAssertEqual(store.library.pinned, project)
        try store.perform(.enable(.countdown, false), expecting: store.library)
        XCTAssertNil(store.library.pinned)
        XCTAssertEqual(store.library.overview.map(\.id), [.dualClock])
        XCTAssertNotEqual(store.library.overviewSignature, signature)
        XCTAssertThrowsError(try store.perform(.pin(.countdown, true), expecting: store.library))
        let restarted = PanelPluginStore(defaults: defaults)
        XCTAssertEqual(restarted.library.plugin(.countdown)?.configuration, project)
        XCTAssertEqual(restarted.library.plugin(.countdown)?.enabled, false)
        try restarted.perform(.enable(.countdown, true), expecting: restarted.library)
        XCTAssertNil(restarted.library.pinned)
        XCTAssertEqual(restarted.library.overviewSignature, signature)
        try restarted.perform(.remove(.dualClock), expecting: restarted.library)
        try restarted.perform(.remove(.countdown), expecting: restarted.library)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        XCTAssertEqual(defaults.data(forKey: PanelLayoutStore.storageKey), layout)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.undoKey))
        XCTAssertNil(defaults.object(forKey: PanelLayoutProfileStore.storageKey))
    }

    func testEditingAndRemovingDoNotLeaveStalePinsOrDuplicatePlugins() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.pin(.dualClock, true), expecting: store.library)
        let swapped = PanelPluginConfiguration.dualClock(first: "America/New_York", second: "Asia/Shanghai")
        try store.perform(.save(swapped), expecting: store.library, now: now)
        XCTAssertEqual(store.library.pinned, swapped)
        XCTAssertEqual(store.library.installed.count, 1)
        try store.perform(.remove(.dualClock), expecting: store.library)
        XCTAssertNil(store.library.pinnedID)
        XCTAssertTrue(PanelPluginStore(defaults: defaults).library.installed.isEmpty)
    }

    func testStaleWindowCannotOverwriteNewerChangesOrRecreateRemovedEntry() throws {
        let first = PanelPluginStore(defaults: defaults)
        let second = PanelPluginStore(defaults: defaults)
        try first.perform(.save(clock), expecting: first.library, now: now)
        second.reload()
        let before = second.library
        try first.perform(.remove(.dualClock), expecting: first.library)
        XCTAssertThrowsError(try second.perform(.save(clock), expecting: before)) {
            XCTAssertEqual($0 as? PanelPluginError, .changed)
        }
        XCTAssertTrue(second.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
    }

    func testInvalidAndFutureVersionsDoNotOverwriteStoredData() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(clock), expecting: store.library)
        try store.perform(.pin(.dualClock, true), expecting: store.library)
        let valid = try XCTUnwrap(defaults.data(forKey: PanelPluginStore.storageKey))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        let installed = try XCTUnwrap(object["installed"] as? [[String: Any]])
        for raw in [Data("bad".utf8), Data(repeating: 32, count: 17000),
                    try JSONSerialization.data(withJSONObject: ["version": 99, "installed": []]),
                    try JSONSerialization.data(withJSONObject: ["version": 1, "installed": [], "pinnedID": "dualClock"]),
                    try JSONSerialization.data(withJSONObject: ["version": 1, "installed": installed + installed])] {
            defaults.set(raw, forKey: PanelPluginStore.storageKey)
            store.reload()
            XCTAssertEqual(store.loadError, .unreadable)
            XCTAssertNil(store.library.pinned)
            XCTAssertThrowsError(try store.perform(.save(clock), expecting: store.library))
            XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), raw)
        }
        defaults.set(valid, forKey: PanelPluginStore.storageKey)
        store.reload()
        XCTAssertEqual(store.library.pinned, clock)
        XCTAssertNil(store.loadError)
    }

    func testValidationRejectsBadCitiesAndDeadlinesButKeepsExpiredProjects() throws {
        let store = PanelPluginStore(defaults: defaults)
        let invalid: [PanelPluginConfiguration] = [
            .dualClock(first: "UTC", second: "UTC"), .dualClock(first: "UTC", second: "Bad/City"),
            .countdown(title: "", deadline: now.addingTimeInterval(60)),
            .countdown(title: String(repeating: "项", count: 41), deadline: now.addingTimeInterval(60)),
            .countdown(title: "A\nB", deadline: now.addingTimeInterval(60)),
            .countdown(title: "A", deadline: now),
            .countdown(title: "A", deadline: now.addingTimeInterval(-60)),
            .countdown(title: "A", deadline: Date(timeIntervalSince1970: .infinity))
        ]
        for config in invalid {
            XCTAssertThrowsError(try store.perform(.save(config), expecting: store.library, now: now))
        }
        XCTAssertNil(defaults.data(forKey: PanelPluginStore.storageKey))
        try store.perform(.save(project), expecting: store.library, now: now)
        let afterDeadline = now.addingTimeInterval(7700)
        try store.perform(.save(clock), expecting: store.library, now: afterDeadline)
        XCTAssertEqual(PanelPluginStore(defaults: defaults).library.plugin(.countdown)?.configuration, project)
    }

    func testClockUsesLocalDatesDSTAndFractionalOffsets() throws {
        let shanghai = CityTime(try XCTUnwrap(ClockCity.find("Asia/Shanghai")), at: now)
        let newYork = try XCTUnwrap(ClockCity.find("America/New_York"))
        let winter = CityTime(newYork, at: now)
        let summer = CityTime(newYork, at: now.addingTimeInterval(181 * 86_400))
        XCTAssertEqual(shanghai.time, "08:00")
        XCTAssertEqual(winter.time, "19:00")
        XCTAssertEqual(winter.date, "12/31")
        XCTAssertEqual(winter.localDay - shanghai.localDay, -1)
        XCTAssertEqual(summer.time, "20:00")
        XCTAssertEqual(summer.offset - winter.offset, 3600)
        XCTAssertEqual(CityTime(try XCTUnwrap(ClockCity.find("Asia/Kolkata")), at: now).utc, "UTC+5:30")
        XCTAssertEqual(CityTime.offsetLabel(-12600), "−3:30")
        let noon = now.addingTimeInterval(10 * 3600 + 120)
        let east = CityTime(try XCTUnwrap(ClockCity.find("Pacific/Kiritimati")), at: noon)
        let west = CityTime(try XCTUnwrap(ClockCity.find("Pacific/Pago_Pago")), at: noon)
        XCTAssertEqual(east.localDay - west.localDay, 2)
    }

    func testClockCatalogSearchAndCityAliases() throws {
        let choices = ClockCity.choices()
        XCTAssertEqual(Set(choices.map(\.id)).count, choices.count)
        XCTAssertGreaterThan(choices.count, 100)
        XCTAssertTrue(choices.contains { $0.matches("new york") && $0.id == "America/New_York" })
        XCTAssertTrue(choices.contains { $0.matches("Asia/Tokyo") })
        XCTAssertEqual(try XCTUnwrap(ClockCity.find("Beijing")).zone.identifier, "Asia/Shanghai")
        XCTAssertNoThrow(try PanelPluginConfiguration.dualClock(first: "Beijing", second: "Asia/Shanghai").validate())
    }

    func testCountdownRoundsUpAndNeverGoesNegative() {
        let end = now.addingTimeInterval(86_400 + 3660)
        let remaining = ProjectTimeRemaining(deadline: end, now: now)
        XCTAssertEqual([remaining.days, remaining.hours, remaining.minutes], [1, 1, 1])
        XCTAssertTrue(remaining.compactLabel.hasSuffix("01:01"))
        XCTAssertEqual(ProjectTimeRemaining(deadline: end, now: end.addingTimeInterval(-0.1)).minutes, 1)
        XCTAssertTrue(ProjectTimeRemaining(deadline: end, now: end).expired)
        XCTAssertTrue(ProjectTimeRemaining(deadline: end, now: end.addingTimeInterval(1)).expired)
        XCTAssertEqual(PanelPluginConfiguration.minute(now.addingTimeInterval(59)), now)
    }

    func testEditorValidatesWithoutLosingDraftAndCancelNeverApplies() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        session.edit(.dualClock, library: store.library, now: now)
        let cities = try XCTUnwrap(session.draft)
        cities.swapCities()
        XCTAssertEqual(cities.first, "America/New_York")
        cities.second = cities.first
        session.save(to: store, now: now)
        XCTAssertTrue(session.draft === cities)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        cities.second = "Europe/Paris"
        session.save(to: store, now: now)
        XCTAssertNil(session.errorMessage)
        XCTAssertNil(session.draft)
        XCTAssertEqual(store.library.plugin(.dualClock)?.configuration, cities.configuration)

        session.edit(.countdown, library: store.library, now: now)
        let draft = try XCTUnwrap(session.draft)
        draft.title = "  上线  "
        draft.deadline = now.addingTimeInterval(30)
        session.save(to: store, now: now)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(session.draft?.title, "  上线  ")
        draft.deadline = now.addingTimeInterval(121)
        session.save(to: store, now: now)
        XCTAssertNil(session.draft)
        XCTAssertEqual(store.library.plugin(.countdown)?.configuration, .countdown(title: "上线", deadline: now.addingTimeInterval(120)))
        session.edit(.countdown, library: store.library, now: now)
        session.draft?.title = "cancel"
        session.draft = nil
        XCTAssertEqual(PanelPluginStore(defaults: defaults).library, store.library)
    }

    func testPinReplacementAndRemovalRequireConfirmationAndGuardAgainstStaleState() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.save(project), expecting: store.library, now: now)
        session.request(.pin(.dualClock, true), in: store, expecting: store.library)
        session.request(.pin(.countdown, true), in: store, expecting: store.library)
        XCTAssertEqual(store.library.pinned, clock)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        XCTAssertEqual(store.library.pinned, project)
        session.request(.remove(.countdown), in: store, expecting: store.library)
        session.confirmation = nil
        XCTAssertEqual(store.library.pinned, project)
        session.request(.remove(.countdown), in: store, expecting: store.library)
        let stale = try XCTUnwrap(session.confirmation)
        let other = PanelPluginStore(defaults: defaults)
        try other.perform(.pin(.countdown, false), expecting: other.library)
        session.confirm(stale, in: store)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(store.library.installed.count, 2)
        session.request(.remove(.countdown), in: store, expecting: store.library)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        XCTAssertNil(store.library.plugin(.countdown))
        XCTAssertNil(store.library.pinnedID)
    }

    func testPinnedLineYieldsToMediaCaptionsAlertsAndExpansion() {
        for expanded in [true, false] {
            for media in [true, false] {
                for alert in [true, false] {
                    for pin in [nil, clock, project] {
                        let result = IslandTickerContent.resolve(expanded: expanded, mediaTicker: media,
                                                                 activityVisible: alert, pinned: pin)
                        if expanded { XCTAssertEqual(result, .none) }
                        else if media { XCTAssertEqual(result, .media) }
                        else if let pin, !alert { XCTAssertEqual(result, .plugin(pin)) }
                        else { XCTAssertEqual(result, .none) }
                    }
                }
            }
        }
    }

    func testPluginSettingsStayOutOfSharedLayoutsAndUndo() throws {
        let store = PanelPluginStore(defaults: defaults)
        let layouts = PanelLayoutStore(defaults: defaults)
        let original = layouts.configuration
        let shared = PanelLayoutPackage(name: "Test", configuration: original)
        let before = try shared.encoded()
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.save(project), expecting: store.library, now: now)
        try store.perform(.overview(.countdown, true), expecting: store.library)
        try store.perform(.pin(.dualClock, true), expecting: store.library)
        XCTAssertEqual(try PanelLayoutPackage(name: "Test", configuration: layouts.configuration).encoded(), before)
        let pluginBytes = defaults.data(forKey: PanelPluginStore.storageKey)
        try layouts.apply(PanelLayoutTemplate.media.configuration, replacingSignature: original.signature)
        try layouts.restore(XCTUnwrap(layouts.availableUndo))
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), pluginBytes)
        XCTAssertEqual(layouts.configuration, original)
    }
}
