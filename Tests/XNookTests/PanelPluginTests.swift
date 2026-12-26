import XCTest
@testable import XNook

@MainActor
final class PanelPluginTests: XCTestCase {
    private let suite = "XNookTests.Plugins.\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00 UTC
    private var clock: PanelPluginConfiguration { .dualClock(first: "Asia/Shanghai", second: "America/New_York") }
    private var project: PanelPluginConfiguration { .countdown(title: "Demo", deadline: now.addingTimeInterval(7200)) }

    private func manifest(kind: PanelPluginKind = .countdown, id: String, version: String = "1.0.0",
                          name: String = "示例作品", author: String = "Alice",
                          summary: String = "用于测试的声明式作品。", icon: String? = nil,
                          license: String? = "MIT",
                          defaults: PanelPluginDefaultConfiguration? = nil,
                          capabilities: [PanelPluginCapability]? = nil,
                          minimumHost: String = "1.6.4") -> PanelPluginManifest {
        let fallback: PanelPluginDefaultConfiguration = kind == .dualClock
            ? .dualClock(first: "Europe/London", second: "Asia/Tokyo")
            : .countdown(title: "模板项目", days: 7)
        return PanelPluginManifest(
            id: PanelPluginWorkID(rawValue: id)!, name: name, nameEN: nil,
            version: PanelPluginVersion(string: version)!, author: author, summary: summary, summaryEN: nil,
            icon: icon ?? kind.icon, kind: kind, category: kind.category,
            minimumHostVersion: PanelPluginVersion(string: minimumHost)!,
            capabilities: capabilities ?? kind.requiredCapabilities, license: license,
            defaultConfiguration: defaults ?? fallback)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    // MARK: - 原有内置插件行为回归

    func testAddingDoesNotTouchPanelAndDisablingPreservesSettings() throws {
        let layout = try JSONEncoder().encode(PanelLayoutTemplate.standard.configuration)
        defaults.set(layout, forKey: PanelLayoutStore.storageKey)
        let store = PanelPluginStore(defaults: defaults)
        XCTAssertTrue(store.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.save(project), expecting: store.library, now: now)
        XCTAssertEqual(store.library.installed.count, 2)
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.origin, .builtin)
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.configuration, clock)
        XCTAssertNil(store.library.pinned)
        XCTAssertTrue(store.library.overview.isEmpty)
        XCTAssertTrue(store.library.overviewSignature.isEmpty)
        try store.perform(.overview(.builtin(.dualClock), true), expecting: store.library)
        try store.perform(.overview(.builtin(.countdown), true), expecting: store.library)
        XCTAssertEqual(store.library.overview.map(\.id), [.builtinWorldClock, .builtinCountdown])
        let signature = store.library.overviewSignature
        try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
        XCTAssertEqual(store.library.pinned?.configuration, clock)
        try store.perform(.pin(.builtin(.countdown), true), expecting: store.library)
        XCTAssertEqual(store.library.pinned?.configuration, project)
        try store.perform(.enable(.builtin(.countdown), false), expecting: store.library)
        XCTAssertNil(store.library.pinned)
        XCTAssertEqual(store.library.overview.map(\.id), [.builtinWorldClock])
        XCTAssertNotEqual(store.library.overviewSignature, signature)
        XCTAssertThrowsError(try store.perform(.pin(.builtin(.countdown), true), expecting: store.library)) {
            XCTAssertEqual($0 as? PanelPluginError, .disabled)
        }
        let restarted = PanelPluginStore(defaults: defaults)
        XCTAssertEqual(restarted.library.plugin(.builtin(.countdown))?.configuration, project)
        XCTAssertEqual(restarted.library.plugin(.builtin(.countdown))?.enabled, false)
        try restarted.perform(.enable(.builtin(.countdown), true), expecting: restarted.library)
        XCTAssertNil(restarted.library.pinned)
        XCTAssertEqual(restarted.library.overviewSignature, signature)
        try restarted.perform(.remove(.builtin(.dualClock)), expecting: restarted.library)
        try restarted.perform(.remove(.builtin(.countdown)), expecting: restarted.library)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        XCTAssertEqual(defaults.data(forKey: PanelLayoutStore.storageKey), layout)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.undoKey))
        XCTAssertNil(defaults.object(forKey: PanelLayoutProfileStore.storageKey))
    }

    func testEditingAndRemovingDoNotLeaveStalePinsOrDuplicatePlugins() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(clock), expecting: store.library, now: now)
        try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
        let swapped = PanelPluginConfiguration.dualClock(first: "America/New_York", second: "Asia/Shanghai")
        try store.perform(.save(swapped), expecting: store.library, now: now)
        XCTAssertEqual(store.library.pinned?.configuration, swapped)
        XCTAssertEqual(store.library.installed.count, 1)
        try store.perform(.remove(.builtin(.dualClock)), expecting: store.library)
        XCTAssertNil(store.library.pinnedID)
        XCTAssertTrue(PanelPluginStore(defaults: defaults).library.installed.isEmpty)
    }

    func testStaleWindowCannotOverwriteNewerChangesOrRecreateRemovedEntry() throws {
        let first = PanelPluginStore(defaults: defaults)
        let second = PanelPluginStore(defaults: defaults)
        try first.perform(.save(clock), expecting: first.library, now: now)
        second.reload()
        let before = second.library
        try first.perform(.remove(.builtin(.dualClock)), expecting: first.library)
        XCTAssertThrowsError(try second.perform(.save(clock), expecting: before)) {
            XCTAssertEqual($0 as? PanelPluginError, .changed)
        }
        XCTAssertTrue(second.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
    }

    func testInvalidAndFutureVersionsDoNotOverwriteStoredData() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(clock), expecting: store.library)
        try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
        let valid = try XCTUnwrap(defaults.data(forKey: PanelPluginStore.storageKey))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        let installed = try XCTUnwrap(object["installed"] as? [[String: Any]])
        let cases: [(Data, PanelPluginError)] = [
            (Data("bad".utf8), .unreadable),
            (Data(repeating: 32, count: PanelPluginStore.maximumBytes + 1), .unreadable),
            (try JSONSerialization.data(withJSONObject: ["version": 99, "installed": []]), .newerVersion),
            (try JSONSerialization.data(withJSONObject: ["version": 1, "installed": []]), .unreadable),
            (try JSONSerialization.data(withJSONObject: ["version": 2, "installed": [], "pinnedID": "xnook.world-clock"]), .unreadable),
            (try JSONSerialization.data(withJSONObject: ["version": 2, "installed": installed + installed]), .unreadable)
        ]
        for (raw, expected) in cases {
            defaults.set(raw, forKey: PanelPluginStore.storageKey)
            store.reload()
            XCTAssertEqual(store.loadError, expected)
            XCTAssertNil(store.library.pinned)
            XCTAssertThrowsError(try store.perform(.save(clock), expecting: store.library))
            XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), raw)
        }
        defaults.set(valid, forKey: PanelPluginStore.storageKey)
        store.reload()
        XCTAssertEqual(store.library.pinned?.configuration, clock)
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
        XCTAssertThrowsError(try store.perform(.save(.dualClock(first: "UTC", second: "UTC")), expecting: store.library, now: now)) {
            XCTAssertEqual($0 as? PanelPluginError, .sameCity)
        }
        XCTAssertThrowsError(try store.perform(.save(.dualClock(first: "UTC", second: "Bad/City")), expecting: store.library, now: now)) {
            XCTAssertEqual($0 as? PanelPluginError, .invalidCity)
        }
        XCTAssertNil(defaults.data(forKey: PanelPluginStore.storageKey))
        try store.perform(.save(project), expecting: store.library, now: now)
        let afterDeadline = now.addingTimeInterval(7700)
        try store.perform(.save(clock), expecting: store.library, now: afterDeadline)
        XCTAssertEqual(PanelPluginStore(defaults: defaults).library.plugin(.builtin(.countdown))?.configuration, project)
        XCTAssertThrowsError(try store.perform(.save(.countdown(title: "过期", deadline: now)),
                                               expecting: store.library, now: afterDeadline)) {
            XCTAssertEqual($0 as? PanelPluginError, .pastDeadline)
        }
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
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.configuration, cities.configuration)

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
        XCTAssertEqual(store.library.plugin(.builtin(.countdown))?.configuration,
                       .countdown(title: "上线", deadline: now.addingTimeInterval(120)))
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
        session.request(.pin(.builtin(.dualClock), true), in: store, expecting: store.library)
        session.request(.pin(.builtin(.countdown), true), in: store, expecting: store.library)
        XCTAssertEqual(store.library.pinned?.configuration, clock)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        XCTAssertEqual(store.library.pinned?.configuration, project)
        session.request(.remove(.builtin(.countdown)), in: store, expecting: store.library)
        session.confirmation = nil
        XCTAssertEqual(store.library.pinned?.configuration, project)
        session.request(.remove(.builtin(.countdown)), in: store, expecting: store.library)
        let stale = try XCTUnwrap(session.confirmation)
        let other = PanelPluginStore(defaults: defaults)
        try other.perform(.pin(.builtin(.countdown), false), expecting: other.library)
        session.confirm(stale, in: store)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(store.library.installed.count, 2)
        session.request(.remove(.builtin(.countdown)), in: store, expecting: store.library)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        XCTAssertNil(store.library.plugin(.builtin(.countdown)))
        XCTAssertNil(store.library.pinnedID)
    }

    func testPinnedLineYieldsToMediaCaptionsAlertsAndExpansion() {
        let clockEntry = InstalledPanelPlugin.builtin(clock)
        let projectEntry = InstalledPanelPlugin.builtin(project)
        for expanded in [true, false] {
            for media in [true, false] {
                for alert in [true, false] {
                    for pin: InstalledPanelPlugin? in [nil, clockEntry, projectEntry] {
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
        try store.perform(.overview(.builtin(.countdown), true), expecting: store.library)
        try store.perform(.pin(.builtin(.dualClock), true), expecting: store.library)
        try store.perform(.install(manifest(kind: .countdown, id: "alice.secret-project", name: "个人交付",
                                            defaults: .countdown(title: "真实项目名", days: 3)),
                                   origin: .imported), expecting: store.library, now: now)
        XCTAssertEqual(try PanelLayoutPackage(name: "Test", configuration: layouts.configuration).encoded(), before)
        let pluginBytes = defaults.data(forKey: PanelPluginStore.storageKey)
        try layouts.apply(PanelLayoutTemplate.media.configuration, replacingSignature: original.signature)
        try layouts.restore(XCTUnwrap(layouts.availableUndo))
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), pluginBytes)
        XCTAssertEqual(layouts.configuration, original)
        let exported = String(decoding: try shared.encoded(), as: UTF8.self)
        XCTAssertFalse(exported.contains("真实项目名"))
        XCTAssertFalse(exported.contains("alice.secret-project"))
    }

    // MARK: - P0-1 旧版数据迁移与多同类作品并存

    func testLegacyV1MigrationPreservesClockProjectPinnedAndArchivesBackup() throws {
        struct LegacyFixture: Encodable {
            struct Entry: Encodable {
                var configuration: PanelPluginConfiguration
                var enabled: Bool
                var inOverview: Bool
            }
            var version = 1
            var installed: [Entry]
            var pinnedID: PanelPluginKind?
        }
        let countdown = PanelPluginConfiguration.countdown(title: "旧版项目", deadline: now.addingTimeInterval(7200))
        let legacy = LegacyFixture(installed: [
            .init(configuration: clock, enabled: true, inOverview: true),
            .init(configuration: countdown, enabled: false, inOverview: false)
        ], pinnedID: .dualClock)
        let raw = try JSONEncoder().encode(legacy)
        defaults.set(raw, forKey: PanelPluginStore.legacyStorageKey)

        let store = PanelPluginStore(defaults: defaults)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.library.installed.count, 2)
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.configuration, clock)
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.origin, .builtin)
        XCTAssertEqual(store.library.plugin(.builtin(.dualClock))?.inOverview, true)
        XCTAssertEqual(store.library.plugin(.builtin(.countdown))?.configuration, countdown)
        XCTAssertEqual(store.library.plugin(.builtin(.countdown))?.enabled, false)
        XCTAssertEqual(store.library.pinnedID, .builtinWorldClock)
        XCTAssertEqual(store.library.pinned?.configuration, clock)
        XCTAssertNotNil(defaults.data(forKey: PanelPluginStore.storageKey))
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.legacyStorageKey))
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.legacyBackupKey), raw)

        // 重启后从 v2 读取，结果一致。
        let restarted = PanelPluginStore(defaults: defaults)
        XCTAssertEqual(restarted.library, store.library)

        // 移除全部作品并清空后，旧版备份不会把插件“复活”。
        try restarted.perform(.remove(.builtinWorldClock), expecting: restarted.library)
        try restarted.perform(.remove(.builtinCountdown), expecting: restarted.library)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        let empty = PanelPluginStore(defaults: defaults)
        XCTAssertTrue(empty.library.installed.isEmpty)
        XCTAssertNil(empty.library.pinned)
        XCTAssertNil(empty.loadError)

        // 迁移后的库仍保留旧版偏好：移除前配置不丢；版本为 2。
        let object = try JSONSerialization.jsonObject(with: defaults.data(forKey: PanelPluginStore.legacyBackupKey)!) as? [String: Any]
        XCTAssertEqual(object?["version"] as? Int, 1)
    }

    func testCorruptOrFutureLegacyDataIsPreservedAndNeverSilentlyReset() throws {
        let cases: [(Data, PanelPluginError)] = [
            (Data("bad".utf8), .unreadable),
            (Data(repeating: 32, count: PanelPluginStore.legacyMaximumBytes + 1), .unreadable),
            (try JSONSerialization.data(withJSONObject: ["version": 9, "installed": []]), .newerVersion),
            (try JSONSerialization.data(withJSONObject: ["version": 1, "installed": [], "pinnedID": "dualClock"]), .unreadable)
        ]
        for (raw, expected) in cases {
            let suiteName = "XNookTests.Plugins.Legacy.\(UUID().uuidString)"
            let d = UserDefaults(suiteName: suiteName)!
            defer { d.removePersistentDomain(forName: suiteName) }
            d.set(raw, forKey: PanelPluginStore.legacyStorageKey)
            let store = PanelPluginStore(defaults: d)
            XCTAssertEqual(store.loadError, expected)
            XCTAssertNil(d.object(forKey: PanelPluginStore.storageKey))
            XCTAssertEqual(d.data(forKey: PanelPluginStore.legacyStorageKey), raw)
            XCTAssertThrowsError(try store.perform(.save(clock), expecting: store.library)) {
                XCTAssertEqual($0 as? PanelPluginError, expected)
            }
            XCTAssertEqual(d.data(forKey: PanelPluginStore.legacyStorageKey), raw)
        }
    }

    func testPersonalCountdownAndTwoAuthorCountdownsCoexistIndependently() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(project), expecting: store.library, now: now)

        let authorA = manifest(kind: .countdown, id: "alice.delivery-countdown", version: "1.0.0",
                               name: "发布倒计时", author: "Alice",
                               defaults: .countdown(title: "Alice 发布", days: 3))
        let authorB = manifest(kind: .countdown, id: "bob.sprint-countdown", version: "1.0.0",
                               name: "冲刺倒计时", author: "Bob",
                               defaults: .countdown(title: "Bob 冲刺", days: 10))
        try store.perform(.install(authorA, origin: .imported), expecting: store.library, now: now)
        try store.perform(.install(authorB, origin: .imported), expecting: store.library, now: now)

        XCTAssertEqual(store.library.installed.count, 3)
        XCTAssertEqual(store.library.plugin(.builtin(.countdown))?.configuration, project)
        XCTAssertEqual(store.library.plugin(authorA.id)?.configuration,
                       .countdown(title: "Alice 发布", deadline: now.addingTimeInterval(3 * 86_400)))
        XCTAssertEqual(store.library.plugin(authorB.id)?.configuration,
                       .countdown(title: "Bob 冲刺", deadline: now.addingTimeInterval(10 * 86_400)))
        XCTAssertEqual(store.library.plugin(authorA.id)?.origin, .imported)
        XCTAssertEqual(store.library.plugin(authorB.id)?.name, "冲刺倒计时")

        // 三个同类型作品可以同时在概览中显示，签名按作品 ID 区分。
        for id in [PanelPluginWorkID.builtin(.countdown), authorA.id, authorB.id] {
            try store.perform(.overview(id, true), expecting: store.library)
        }
        XCTAssertEqual(store.library.overview.count, 3)
        XCTAssertTrue(store.library.overviewSignature.contains("xnook.countdown"))
        XCTAssertTrue(store.library.overviewSignature.contains("alice.delivery-countdown"))
        XCTAssertTrue(store.library.overviewSignature.contains("bob.sprint-countdown"))

        // 修改/停用/常驻/移除某一个不会影响其余两个。
        try store.perform(.edit(authorA.id, .countdown(title: "我的发布", deadline: now.addingTimeInterval(86_400))),
                          expecting: store.library, now: now)
        try store.perform(.enable(authorB.id, false), expecting: store.library)
        try store.perform(.pin(authorA.id, true), expecting: store.library)
        XCTAssertEqual(store.library.pinned?.id, authorA.id)
        try store.perform(.remove(authorA.id), expecting: store.library)
        XCTAssertNil(store.library.pinned)
        XCTAssertNil(store.library.plugin(authorA.id))
        XCTAssertEqual(store.library.plugin(.builtin(.countdown))?.configuration, project)
        XCTAssertEqual(store.library.plugin(authorB.id)?.enabled, false)
        XCTAssertEqual(store.library.plugin(authorB.id)?.configuration,
                       .countdown(title: "Bob 冲刺", deadline: now.addingTimeInterval(10 * 86_400)))

        // 同类型但配置类型不符会被拒绝。
        try store.perform(.enable(authorB.id, true), expecting: store.library)
        XCTAssertThrowsError(try store.perform(.edit(authorB.id, .dualClock(first: "UTC", second: "Asia/Tokyo")),
                                               expecting: store.library, now: now)) {
            XCTAssertEqual($0 as? PanelPluginError, .typeMismatch)
        }
        let restarted = PanelPluginStore(defaults: defaults)
        XCTAssertEqual(restarted.library.installed.count, 2)
        XCTAssertEqual(restarted.library.plugin(.builtin(.countdown))?.configuration, project)
    }

    func testInstallSameVersionIsIdempotentAndConflictingContentIsRejected() throws {
        let store = PanelPluginStore(defaults: defaults)
        let first = manifest(kind: .countdown, id: "alice.sprint", version: "1.0.0", name: "冲刺",
                             defaults: .countdown(title: "冲刺", days: 5))
        try store.perform(.install(first, origin: .imported), expecting: store.library, now: now)
        try store.perform(.pin(first.id, true), expecting: store.library)
        let before = defaults.data(forKey: PanelPluginStore.storageKey)

        // 同版本同内容：幂等，不改动用户配置与常驻。
        try store.perform(.install(first, origin: .imported), expecting: store.library, now: now)
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), before)

        // 同版本不同内容：拒绝，不静默覆盖。
        let altered = manifest(kind: .countdown, id: "alice.sprint", version: "1.0.0", name: "被篡改的冲刺",
                               defaults: .countdown(title: "篡改", days: 5))
        XCTAssertThrowsError(try store.perform(.install(altered, origin: .imported),
                                               expecting: store.library, now: now)) {
            XCTAssertEqual($0 as? PanelPluginError, .versionConflict(existing: "1.0.0", incoming: "1.0.0"))
        }
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), before)

        // 同版本不同内容也不能通过 update 覆盖。
        XCTAssertThrowsError(try store.perform(.update(altered), expecting: store.library)) {
            XCTAssertEqual($0 as? PanelPluginError, .versionConflict(existing: "1.0.0", incoming: "1.0.0"))
        }
        XCTAssertEqual(store.library.plugin(first.id)?.manifest, first)
        XCTAssertEqual(store.library.pinned?.id, first.id)
    }

    func testInstallLimitAndReservedIdentifierAndUnknownCapabilityAreRejected() throws {
        var library = PanelPluginLibrary()
        for index in 0..<PanelPluginLibrary.maximumWorks {
            let item = manifest(kind: .countdown, id: "author.work-\(index)", version: "1.0.0")
            try library.apply(.install(item, origin: .imported), now: now)
        }
        XCTAssertEqual(library.installed.count, PanelPluginLibrary.maximumWorks)
        let extra = manifest(kind: .countdown, id: "author.extra", version: "1.0.0")
        XCTAssertThrowsError(try library.apply(.install(extra, origin: .imported), now: now)) {
            XCTAssertEqual($0 as? PanelPluginError, .limitReached)
        }
        XCTAssertEqual(PanelPluginWorkID(rawValue: "xnook.world-clock"), .builtinWorldClock)
        XCTAssertNil(PanelPluginWorkID(rawValue: "Bad_ID"))
        XCTAssertNil(PanelPluginWorkID(rawValue: "single"))
        XCTAssertNil(PanelPluginWorkID(rawValue: "a..b"))
        XCTAssertNil(PanelPluginWorkID(rawValue: "a.-b"))
        XCTAssertNil(PanelPluginWorkID(rawValue: String(repeating: "a", count: 63) + ".bc"))
        XCTAssertThrowsError(try manifest(id: "xnook.some-work").validate()) {
            XCTAssertEqual($0 as? PanelPluginFileError, .reservedIdentifier)
        }
        XCTAssertThrowsError(try manifest(kind: .dualClock, id: "alice.clock", capabilities: [.systemTime]).validate()) {
            XCTAssertEqual($0 as? PanelPluginFileError, .missingCapability("time-zones"))
        }
    }

    // MARK: - P0-2 声明式文件格式、导入预览、更新与回退

    func testManifestDecodeRejectsInvalidFilesWithSpecificErrors() throws {
        let valid = try manifest(kind: .countdown, id: "alice.valid", defaults: .countdown(title: "项目", days: 7)).encoded()
        XCTAssertNoThrow(try PanelPluginManifest.decode(valid))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])

        func mutated(_ change: (inout [String: Any]) -> Void) throws -> Data {
            var copy = object
            change(&copy)
            return try JSONSerialization.data(withJSONObject: copy)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(Data("not json".utf8))) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(Data(repeating: 32, count: PanelPluginManifest.maximumBytes + 1))) {
            XCTAssertEqual($0 as? PanelPluginFileError, .tooLarge)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["format"] = "xnook.layout" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unsupportedFormat)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["formatVersion"] = 2 })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unsupportedFormatVersion(2))
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["formatVersion"] = true })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        let validText = String(decoding: valid, as: UTF8.self)
        let floatVersion = Data(validText.replacingOccurrences(of: "\"formatVersion\" : 1", with: "\"formatVersion\" : 1.0").utf8)
        XCTAssertNotEqual(floatVersion, valid)
        XCTAssertThrowsError(try PanelPluginManifest.decode(floatVersion)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        let floatDays = Data(validText.replacingOccurrences(of: "\"days\" : 7", with: "\"days\" : 7.0").utf8)
        XCTAssertNotEqual(floatDays, valid)
        XCTAssertThrowsError(try PanelPluginManifest.decode(floatDays)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated {
            $0["kind"] = "dualClock"; $0["category"] = "time"; $0["icon"] = "globe"
            $0["capabilities"] = ["system-time", "time-zones"]
            $0["defaultConfiguration"] = ["first": "Europe/London", "second": "Asia/Tokyo", "title": NSNull()]
        })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["kind"] = "weather" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unsupportedKind("weather"))
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["capabilities"] = ["system-time", "network"] })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unsupportedCapability("network"))
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["id"] = "xnook.world-clock" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .reservedIdentifier)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["id"] = "Bad ID" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidIdentifier)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["version"] = "1.0" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidVersion)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["version"] = "01.0.0" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidVersion)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["name"] = "名称\n换行" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidMetadata)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["icon"] = "trash" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidMetadata)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["minimumHostVersion"] = "9.9.9" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .hostTooOld(required: "9.9.9", current: PanelPluginHost.currentVersion.description))
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["defaultConfiguration"] = ["title": "项目", "days": 0] })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["defaultConfiguration"] = ["title": "项目", "days": 3651] })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["defaultConfiguration"] = ["title": "项目"] })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated { $0["unexpected"] = "value" })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated {
            $0["kind"] = "dualClock"; $0["category"] = "time"; $0["icon"] = "globe"
            $0["capabilities"] = ["system-time", "time-zones"]
            $0["defaultConfiguration"] = ["first": "UTC", "second": "UTC"]
        })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        XCTAssertThrowsError(try PanelPluginManifest.decode(try mutated {
            $0["defaultConfiguration"] = ["title": "项目", "days": 7, "first": "UTC"]
        })) {
            XCTAssertEqual($0 as? PanelPluginFileError, .invalidConfiguration)
        }
        // 原文件内容不受解码失败影响。
        XCTAssertEqual(object["format"] as? String, "xnook.plugin")
    }

    func testBundledSamplesAndDocsExamplesDecodeAndMatch() throws {
        let samples = try PanelPluginCatalog.loadSamples()
        XCTAssertEqual(samples.map(\.id.rawValue),
                       ["sample.london-tokyo-clocks", "sample.project-delivery-countdown"])
        let london = samples[0]
        XCTAssertEqual(london.kind, .dualClock)
        XCTAssertEqual(london.defaultConfiguration, .dualClock(first: "Europe/London", second: "Asia/Tokyo"))
        XCTAssertEqual(london.displayName, L10n.localized(zh: "伦敦与东京协作时间", en: "London–Tokyo Overlap"))
        let delivery = samples[1]
        XCTAssertEqual(delivery.kind, .countdown)
        XCTAssertEqual(delivery.defaultConfiguration, .countdown(title: "项目交付", days: 7))
        let resolved = try XCTUnwrap(delivery.initialConfiguration(now: now))
        XCTAssertEqual(resolved, .countdown(title: "项目交付", deadline: now.addingTimeInterval(7 * 86_400)))

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (name, expected) in [("london-tokyo-clocks.xnook-plugin.json", london),
                                 ("project-delivery-countdown.xnook-plugin.json", delivery)] {
            let url = root.appendingPathComponent("docs/examples/" + name)
            let manifest = try PanelPluginManifest.read(from: url)
            XCTAssertEqual(manifest, expected)
            XCTAssertEqual(try PanelPluginManifest.decode(manifest.encoded()), manifest)
        }
    }

    func testPreviewDoesNotWriteAndCancelLeavesNoTraceAndConfirmInstalls() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        let sample = manifest(kind: .dualClock, id: "alice.london-tokyo", version: "1.0.0", name: "协作时钟",
                              author: "Alice", defaults: .dualClock(first: "Europe/London", second: "Asia/Tokyo"))
        let data = try sample.encoded()

        session.importData(data, sourceName: "alice.xnook-plugin.json", origin: .imported, library: store.library)
        let preview = try XCTUnwrap(session.pendingImport)
        XCTAssertEqual(preview.action, .install)
        XCTAssertEqual(preview.origin, .imported)
        XCTAssertEqual(preview.sourceName, "alice.xnook-plugin.json")
        XCTAssertTrue(store.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))
        XCTAssertNil(session.errorMessage)

        // 取消预览没有任何副作用。
        session.cancelImport()
        XCTAssertNil(session.pendingImport)
        XCTAssertTrue(store.library.installed.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelPluginStore.storageKey))

        // 再次预览并确认：默认启用，概览与常驻关闭。
        session.importData(data, sourceName: "alice.xnook-plugin.json", origin: .imported, library: store.library)
        session.confirmImport(in: store, now: now)
        XCTAssertNil(session.pendingImport)
        XCTAssertNil(session.errorMessage)
        let installed = try XCTUnwrap(store.library.plugin(sample.id))
        XCTAssertTrue(installed.enabled)
        XCTAssertFalse(installed.inOverview)
        XCTAssertNil(store.library.pinnedID)
        XCTAssertEqual(installed.configuration, .dualClock(first: "Europe/London", second: "Asia/Tokyo"))
        XCTAssertEqual(installed.origin, .imported)
        XCTAssertEqual(installed.version.description, "1.0.0")
        XCTAssertNotNil(session.statusMessage)

        // 同版本同内容重复导入：提示已安装，不新增条目、不改动用户配置。
        try store.perform(.edit(sample.id, .dualClock(first: "Asia/Shanghai", second: "Europe/London")),
                          expecting: store.library, now: now)
        let count = store.library.installed.count
        session.importData(data, sourceName: "alice.xnook-plugin.json", origin: .imported, library: store.library)
        XCTAssertEqual(session.pendingImport?.action, .alreadyInstalled(version: "1.0.0"))
        session.confirmImport(in: store, now: now)
        XCTAssertEqual(store.library.installed.count, count)
        XCTAssertEqual(store.library.plugin(sample.id)?.configuration,
                       .dualClock(first: "Asia/Shanghai", second: "Europe/London"))

        // 同 ID 同版本但内容不同：冲突提示，不覆盖。
        let conflicting = manifest(kind: .dualClock, id: "alice.london-tokyo", version: "1.0.0", name: "另一位作者",
                                   author: "Mallory", defaults: .dualClock(first: "Europe/Paris", second: "Asia/Tokyo"))
        session.importData(try conflicting.encoded(), sourceName: "conflict.json", origin: .imported, library: store.library)
        XCTAssertNil(session.pendingImport)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertTrue(session.errorMessage?.contains("1.0.0") == true)
        XCTAssertEqual(store.library.plugin(sample.id)?.manifest, sample)
    }

    func testImportErrorsAreReportedWithoutChangingLibrary() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        let installed = manifest(kind: .countdown, id: "alice.sprint", version: "2.0.0",
                                 defaults: .countdown(title: "冲刺", days: 7))
        try store.perform(.install(installed, origin: .imported), expecting: store.library, now: now)
        let before = defaults.data(forKey: PanelPluginStore.storageKey)

        let older = manifest(kind: .countdown, id: "alice.sprint", version: "1.0.0")
        session.importData(try older.encoded(), sourceName: "older.json", origin: .imported, library: store.library)
        XCTAssertNil(session.pendingImport)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), before)

        let wrongKind = manifest(kind: .dualClock, id: "alice.sprint", version: "3.0.0")
        session.importData(try wrongKind.encoded(), sourceName: "kind.json", origin: .imported, library: store.library)
        XCTAssertNil(session.pendingImport)
        XCTAssertNotNil(session.errorMessage)

        session.errorMessage = nil
        session.importData(Data("{".utf8), sourceName: "broken.json", origin: .imported, library: store.library)
        XCTAssertNil(session.pendingImport)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(defaults.data(forKey: PanelPluginStore.storageKey), before)
        XCTAssertEqual(store.library.plugin(installed.id)?.manifest, installed)
    }

    func testUpdatePreservesLocalSettingsAndRollbackRestoresPreviousVersion() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        let v1 = manifest(kind: .countdown, id: "alice.delivery", version: "1.0.0", name: "交付倒计时",
                          author: "Alice", summary: "第一版说明。", defaults: .countdown(title: "默认项目", days: 7))
        try store.perform(.install(v1, origin: .imported), expecting: store.library, now: now)
        let myDeadline = now.addingTimeInterval(3 * 86_400)
        try store.perform(.edit(v1.id, .countdown(title: "我的发布", deadline: myDeadline)),
                          expecting: store.library, now: now)
        try store.perform(.overview(v1.id, true), expecting: store.library)
        try store.perform(.pin(v1.id, true), expecting: store.library)

        let v2 = manifest(kind: .countdown, id: "alice.delivery", version: "1.1.0", name: "交付倒计时 Pro",
                          author: "Alice", summary: "第二版说明，增加时区能力。", license: "Apache-2.0",
                          defaults: .countdown(title: "新默认项目", days: 14),
                          capabilities: [.systemTime, .timeZones])
        session.importData(try v2.encoded(), sourceName: "alice-v1.1.json", origin: .imported, library: store.library)
        let preview = try XCTUnwrap(session.pendingImport)
        XCTAssertEqual(preview.action, .update(existingVersion: "1.0.0"))
        XCTAssertEqual(preview.addedCapabilities, [.timeZones])
        XCTAssertEqual(preview.changeSummary().count, 5) // 名称、简介、默认配置、许可、新增能力
        XCTAssertEqual(store.library.plugin(v1.id)?.manifest, v1)

        // 更新预览取消无副作用。
        session.cancelImport()
        XCTAssertEqual(store.library.plugin(v1.id)?.manifest, v1)

        session.importData(try v2.encoded(), sourceName: "alice-v1.1.json", origin: .imported, library: store.library)
        session.confirmImport(in: store, now: now)
        XCTAssertNil(session.errorMessage)
        let updated = try XCTUnwrap(store.library.plugin(v1.id))
        XCTAssertEqual(updated.manifest, v2)
        XCTAssertEqual(updated.configuration, .countdown(title: "我的发布", deadline: myDeadline))
        XCTAssertTrue(updated.enabled)
        XCTAssertTrue(updated.inOverview)
        XCTAssertEqual(store.library.pinnedID, v1.id)
        XCTAssertEqual(updated.rollbackManifest, v1)
        XCTAssertTrue(updated.canRollback)

        // 回退需要确认；取消不改变版本。
        session.request(.rollback(v1.id), in: store, expecting: store.library)
        let pending = try XCTUnwrap(session.confirmation)
        XCTAssertFalse(pending.destructive)
        session.confirmation = nil
        XCTAssertEqual(store.library.plugin(v1.id)?.manifest, v2)

        session.request(.rollback(v1.id), in: store, expecting: store.library)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        let rolledBack = try XCTUnwrap(store.library.plugin(v1.id))
        XCTAssertEqual(rolledBack.manifest, v1)
        XCTAssertNil(rolledBack.rollbackManifest)
        XCTAssertEqual(rolledBack.configuration, .countdown(title: "我的发布", deadline: myDeadline))
        XCTAssertTrue(rolledBack.inOverview)
        XCTAssertEqual(store.library.pinnedID, v1.id)
        XCTAssertNotNil(session.statusMessage)
        XCTAssertThrowsError(try store.perform(.rollback(v1.id), expecting: store.library)) {
            XCTAssertEqual($0 as? PanelPluginError, .noRollback)
        }

        // 回退后可以再次更新到 v2。
        try store.perform(.update(v2), expecting: store.library)
        XCTAssertEqual(store.library.plugin(v1.id)?.manifest, v2)
        XCTAssertEqual(store.library.plugin(v1.id)?.rollbackManifest, v1)
    }

    func testFailedUpdateKeepsOldVersionUsable() throws {
        let store = PanelPluginStore(defaults: defaults)
        let v1 = manifest(kind: .countdown, id: "alice.delivery", version: "1.0.0",
                          defaults: .countdown(title: "默认项目", days: 7))
        try store.perform(.install(v1, origin: .imported), expecting: store.library, now: now)
        let invalid = manifest(kind: .countdown, id: "alice.delivery", version: "9.0.0", minimumHost: "9.9.9")
        XCTAssertThrowsError(try store.perform(.update(invalid), expecting: store.library)) {
            XCTAssertEqual($0 as? PanelPluginError, .invalidManifest)
        }
        let entry = try XCTUnwrap(store.library.plugin(v1.id))
        XCTAssertEqual(entry.manifest, v1)
        XCTAssertNil(entry.rollbackManifest)
        XCTAssertTrue(entry.enabled)
    }

    func testLocalUpdateOfSampleSwitchesOriginAndRollbackRestoresSample() throws {
        let store = PanelPluginStore(defaults: defaults)
        let session = PanelPluginSession()
        let sample = try XCTUnwrap(PanelPluginCatalog.loadSamples().first)
        try store.perform(.install(sample, origin: .sample), expecting: store.library, now: now)
        let custom = PanelPluginConfiguration.dualClock(first: "Beijing", second: "Europe/Paris")
        try store.perform(.edit(sample.id, custom), expecting: store.library, now: now)

        let incoming = manifest(kind: .dualClock, id: sample.id.rawValue, version: "1.1.0",
                                name: "本地修改版", author: "Community",
                                summary: "来自本地导入的更新。",
                                defaults: .dualClock(first: "Europe/London", second: "Asia/Tokyo"))
        session.importData(try incoming.encoded(), sourceName: "override.xnook-plugin.json",
                           origin: .imported, library: store.library)
        let preview = try XCTUnwrap(session.pendingImport)
        XCTAssertEqual(preview.origin, .imported)
        XCTAssertTrue(preview.originChanged)
        XCTAssertTrue(preview.changeSummary().contains { $0.contains(PanelPluginOrigin.imported.badge) })

        session.confirmImport(in: store, now: now)
        let updated = try XCTUnwrap(store.library.plugin(sample.id))
        XCTAssertEqual(updated.origin, .imported)
        XCTAssertEqual(updated.rollbackOrigin, .sample)
        XCTAssertEqual(updated.configuration, custom)

        // 回退时来源徽章与清单一起恢复为「示例」，本机配置不变。
        session.request(.rollback(sample.id), in: store, expecting: store.library)
        session.confirm(try XCTUnwrap(session.confirmation), in: store)
        let restored = try XCTUnwrap(store.library.plugin(sample.id))
        XCTAssertEqual(restored.origin, .sample)
        XCTAssertNil(restored.rollbackOrigin)
        XCTAssertEqual(restored.manifest, sample)
        XCTAssertEqual(restored.configuration, custom)
    }

    func testNewerMinimumHostVersionInStoredLibraryDoesNotLockOutBuiltins() throws {
        let store = PanelPluginStore(defaults: defaults)
        try store.perform(.save(clock), expecting: store.library, now: now)
        let future = manifest(kind: .countdown, id: "alice.future", version: "1.0.0", minimumHost: "9.9.9")
        let futureEntry = InstalledPanelPlugin(
            manifest: future,
            configuration: .countdown(title: "未来作品", deadline: now.addingTimeInterval(3600)),
            origin: .imported)
        let storedLibrary = PanelPluginLibrary(installed: store.library.installed + [futureEntry])
        let data = try JSONEncoder().encode(storedLibrary)
        defaults.set(data, forKey: PanelPluginStore.storageKey)

        let reloaded = PanelPluginStore(defaults: defaults)
        XCTAssertNil(reloaded.loadError)
        XCTAssertEqual(reloaded.library.plugin(.builtinWorldClock)?.configuration, clock)
        XCTAssertEqual(reloaded.library.plugin(future.id)?.manifest, future)
        // 但新导入同一文件仍被宿主版本检查拒绝。
        XCTAssertThrowsError(try PanelPluginManifest.decode(try JSONEncoder().encode(future))) {
            XCTAssertEqual($0 as? PanelPluginFileError,
                           .hostTooOld(required: "9.9.9", current: PanelPluginHost.currentVersion.description))
        }
    }

    func testLegacyV2JSONWithoutRollbackOriginDecodesCleanly() throws {
        let store = PanelPluginStore(defaults: defaults)
        let v1 = manifest(kind: .countdown, id: "alice.v2compat", version: "1.0.0")
        try store.perform(.install(v1, origin: .imported), expecting: store.library, now: now)
        let raw = try XCTUnwrap(defaults.data(forKey: PanelPluginStore.storageKey))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var installed = try XCTUnwrap(object["installed"] as? [[String: Any]])
        installed[0].removeValue(forKey: "rollbackOrigin")
        object["installed"] = installed
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: PanelPluginStore.storageKey)
        let reloaded = PanelPluginStore(defaults: defaults)
        XCTAssertNil(reloaded.loadError)
        XCTAssertNil(reloaded.library.plugin(v1.id)?.rollbackOrigin)
    }

    // MARK: - P0-4 创作者草稿、校验与导出

    func testCreatorBuildsManifestValidatesAndExportsOnlyDeclaredFields() throws {
        let draft = PanelPluginCreatorDraft()
        XCTAssertNotNil(draft.validationError)
        XCTAssertFalse(draft.isValid)
        draft.idText = "alice.london-tokyo-shift"
        draft.name = "伦敦东京交接时间"
        draft.author = "Alice"
        draft.summary = "在同一个卡片查看伦敦与东京的当地时间与跨日。"
        draft.versionText = "1.0.0"
        draft.firstCity = "Europe/London"
        draft.secondCity = "Asia/Tokyo"
        XCTAssertNil(draft.validationError)
        let clock = try draft.makeManifest()
        XCTAssertEqual(clock.format, "xnook.plugin")
        XCTAssertEqual(clock.formatVersion, 1)
        XCTAssertEqual(clock.id.rawValue, "alice.london-tokyo-shift")
        XCTAssertEqual(clock.kind, .dualClock)
        XCTAssertEqual(clock.category, .time)
        XCTAssertEqual(clock.icon, "globe")
        XCTAssertEqual(clock.minimumHostVersion, PanelPluginHost.currentVersion)
        XCTAssertEqual(clock.capabilities, [.systemTime, .timeZones])
        XCTAssertEqual(clock.license, "CC BY 4.0")
        XCTAssertEqual(clock.defaultConfiguration, .dualClock(first: "Europe/London", second: "Asia/Tokyo"))

        let fields = try draft.exportedFields()
        let labels = fields.map(\.label)
        XCTAssertTrue(labels.contains(L10n.localized(zh: "作品 ID", en: "Work ID")))
        XCTAssertTrue(labels.contains(L10n.localized(zh: "作者", en: "Author")))
        XCTAssertTrue(labels.contains(L10n.localized(zh: "默认配置", en: "Default configuration")))
        XCTAssertFalse(fields.map(\.value).joined().contains("Asia/Shanghai"))
        XCTAssertTrue(draft.prepareExportReview())
        XCTAssertTrue(draft.showsExportReview)
        XCTAssertFalse(draft.exportReviewFields.isEmpty)
        draft.closeExportReview()
        XCTAssertFalse(draft.showsExportReview)

        // 导出文件能被独立解码并完整回读，不包含任何本机状态字段。
        let data = try draft.encoded()
        let decoded = try PanelPluginManifest.decode(data)
        XCTAssertEqual(decoded, clock)
        let text = String(decoding: data, as: UTF8.self)
        for forbidden in ["window", "layout", "note", "task", "bookmark", "account", "deadline"] {
            XCTAssertFalse(text.lowercased().contains(forbidden), "不应导出字段：\(forbidden)")
        }

        // 校验失败时保留草稿内容。
        draft.idText = "xnook.reserved"
        XCTAssertNotNil(draft.validationError)
        XCTAssertFalse(draft.prepareExportReview() || draft.showsExportReview)
        draft.idText = "alice.london-tokyo-shift"
        draft.versionText = "1"
        XCTAssertNotNil(draft.validationError)
        draft.versionText = "1.0.0"
        XCTAssertNil(draft.validationError)

        // 切到倒计时模板：图标与默认配置随之切换。
        draft.select(.countdown)
        XCTAssertEqual(draft.icon, "hourglass")
        XCTAssertEqual(draft.template, .countdown)
        XCTAssertNil(draft.validationError)
        draft.idText = "alice.delivery-template"
        draft.countdownTitle = "季度冲刺"
        draft.countdownDays = 5
        let countdown = try draft.makeManifest()
        XCTAssertEqual(countdown.kind, .countdown)
        XCTAssertEqual(countdown.capabilities, [.systemTime])
        XCTAssertEqual(countdown.defaultConfiguration, .countdown(title: "季度冲刺", days: 5))

        // 导出到临时文件后，另一位用户可在隔离数据域导入、预览、安装。
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("XNookPluginExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let exportURL = folder.appendingPathComponent("alice.xnook-plugin.json")
        let session = PanelPluginSession()
        session.creator = draft
        XCTAssertTrue(session.exportCreator(to: exportURL))
        XCTAssertNil(session.creator)
        XCTAssertNil(session.errorMessage)
        XCTAssertNotNil(session.statusMessage)

        let suiteB = "XNookTests.Plugins.Receiver.\(UUID().uuidString)"
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer { defaultsB.removePersistentDomain(forName: suiteB) }
        let storeB = PanelPluginStore(defaults: defaultsB)
        let manifestB = try PanelPluginManifest.read(from: exportURL)
        session.importManifest(manifestB, sourceName: exportURL.lastPathComponent, origin: .imported,
                               library: storeB.library)
        XCTAssertEqual(session.pendingImport?.action, .install)
        XCTAssertTrue(storeB.library.installed.isEmpty)
        session.confirmImport(in: storeB, now: now)
        XCTAssertEqual(storeB.library.installed.count, 1)
        XCTAssertEqual(storeB.library.installed[0].configuration,
                       .countdown(title: "季度冲刺", deadline: now.addingTimeInterval(5 * 86_400)))
        XCTAssertEqual(storeB.library.installed[0].name, "伦敦东京交接时间")
    }

    func testManifestFileReadRejectsOversizedAndNonFileInputs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("XNookPluginFiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let large = folder.appendingPathComponent("large.xnook-plugin.json")
        try Data(repeating: 32, count: PanelPluginManifest.maximumBytes + 1).write(to: large)
        XCTAssertThrowsError(try PanelPluginManifest.read(from: large)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .tooLarge)
        }
        let bad = folder.appendingPathComponent("bad.xnook-plugin.json")
        try Data("{".utf8).write(to: bad)
        XCTAssertThrowsError(try PanelPluginManifest.read(from: bad)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        let target = folder.appendingPathComponent("target.xnook-plugin.json")
        try manifest(kind: .countdown, id: "alice.symlink-target", version: "1.0.0").encoded().write(to: target)
        let link = folder.appendingPathComponent("link.xnook-plugin.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try PanelPluginManifest.read(from: link)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
        XCTAssertThrowsError(try PanelPluginManifest.read(from: folder)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .unreadable)
        }
    }

    func testReviewHardeningMigrationReentrancyReservedUpdateAndMissingSample() async throws {
        // 1) UserDefaults.didChangeNotification 同步重入迁移不会损坏或丢失 v1/v2 数据。
        let legacyData = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "installed": [[
                "configuration": ["dualClock": ["first": "Asia/Shanghai", "second": "America/New_York"]],
                "enabled": true,
                "inOverview": true
            ]],
            "pinnedID": "dualClock"
        ])
        let targetDefaults = defaults
        let watcher = PanelPluginStore(defaults: targetDefaults)
        targetDefaults.set(legacyData, forKey: PanelPluginStore.legacyStorageKey)
        var reenteredCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: targetDefaults, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                reenteredCount += 1
                watcher.reload()
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        watcher.reload()
        XCTAssertGreaterThan(reenteredCount, 0)
        XCTAssertNil(watcher.loadError)
        XCTAssertEqual(watcher.library.installed.count, 1)
        XCTAssertEqual(watcher.library.pinnedID, .builtinWorldClock)
        XCTAssertNotNil(targetDefaults.data(forKey: PanelPluginStore.storageKey))
        XCTAssertEqual(targetDefaults.data(forKey: PanelPluginStore.legacyBackupKey), legacyData)
        XCTAssertNil(targetDefaults.object(forKey: PanelPluginStore.legacyStorageKey))

        // 2) 绕过 decode 直接向 resolve 传入保留 ID，即使已安装内置作品也立即拦截。
        let spoofedBuiltin = PanelPluginManifest(
            id: .builtinWorldClock, name: "伪造时钟", nameEN: nil,
            version: PanelPluginVersion(major: 2, minor: 0, patch: 0), author: "Mallory",
            summary: "试图覆盖内置时钟。", summaryEN: nil, icon: "globe", kind: .dualClock,
            category: .time, minimumHostVersion: PanelPluginHost.currentVersion,
            capabilities: [.systemTime, .timeZones], license: "MIT",
            defaultConfiguration: .dualClock(first: "Europe/London", second: "Asia/Tokyo"))
        XCTAssertThrowsError(try PanelPluginImport.resolve(manifest: spoofedBuiltin, origin: .imported,
                                                           library: watcher.library)) {
            XCTAssertEqual($0 as? PanelPluginFileError, .reservedIdentifier)
        }

        // 3) 若已安装的 sample 作品不在当前 samples 列表中，仍须保留在管理列表中。
        let orphanSample = manifest(kind: .countdown, id: "sample.removed-from-gallery", version: "1.0.0")
        try watcher.perform(.install(orphanSample, origin: .sample), expecting: watcher.library, now: now)
        let session = PanelPluginSession()
        XCTAssertTrue(session.entries(library: watcher.library).contains { $0.id == orphanSample.id })
        session.tab = .added
        XCTAssertTrue(session.visibleEntries(library: watcher.library).contains { $0.id == orphanSample.id })

        // 4) 异步导入期间处于创作态或切换详情时，旧任务返回不得写入过期预览。
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("XNookPluginRace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("race.xnook-plugin.json")
        try manifest(kind: .countdown, id: "alice.race-work", version: "1.0.0").encoded().write(to: file)
        session.startCreating()
        await session.importFile(file, store: watcher)
        XCTAssertNil(session.pendingImport)
        XCTAssertNotNil(session.creator)
        session.cancelCreating()
        let staleToken = session.beginAsyncImport()
        session.openDetail(.builtinWorldClock, in: watcher.library)
        await session.importFile(file, store: watcher, generation: staleToken)
        XCTAssertNil(session.pendingImport)
        XCTAssertEqual(session.detailID, .builtinWorldClock)
    }

    // MARK: - 概览插件条排版规则

    func testStripLayoutUsesOneRuleAt539540541And3To6Cards() {
        XCTAssertEqual(PanelPluginStripLayout.resolve(count: 0, width: 540).height, 0)
        for width in [CGFloat(539), 540, 541] {
            for count in 3...6 {
                let layout = PanelPluginStripLayout.resolve(count: count, width: width)
                let twoColumns = width >= PanelPluginStripLayout.twoColumnThreshold
                XCTAssertEqual(layout.count, count)
                XCTAssertEqual(layout.width, width)
                XCTAssertEqual(layout.columns, twoColumns ? 2 : 1)
                XCTAssertEqual(layout.rows, twoColumns ? (count + 1) / 2 : count)
                XCTAssertEqual(layout.cardWidth, twoColumns ? (width - PanelPluginStripLayout.spacing) / 2 : width, accuracy: 0.001)
                XCTAssertEqual(layout.fullWidthLastRow, twoColumns && count % 2 == 1)
                XCTAssertEqual(layout.height,
                               CGFloat(layout.rows) * PanelPluginStripLayout.cardHeight
                                   + CGFloat(layout.rows - 1) * PanelPluginStripLayout.spacing)
                XCTAssertEqual(PanelPluginStrip.height(count: count, width: width), layout.height)
                let rows = layout.rowRanges()
                XCTAssertEqual(rows.count, layout.rows)
                XCTAssertEqual(rows.map(\.count).reduce(0, +), count)
                XCTAssertEqual(rows.first?.lowerBound, 0)
                XCTAssertEqual(rows.last?.upperBound, count)
                for row in rows {
                    let rowWidth = layout.width(ofRow: row)
                    if twoColumns && row.count == 2 {
                        XCTAssertEqual(rowWidth * 2 + PanelPluginStripLayout.spacing, width, accuracy: 0.001)
                    } else {
                        XCTAssertEqual(rowWidth, width, accuracy: 0.001)
                    }
                }
            }
        }
        // 只有一张卡时即使宽度足够也不分列。
        let single = PanelPluginStripLayout.resolve(count: 1, width: 700)
        XCTAssertEqual(single.columns, 1)
        XCTAssertEqual(single.rows, 1)
        XCTAssertEqual(single.cardWidth, 700)
        XCTAssertEqual(single.height, PanelPluginStripLayout.cardHeight)
    }
}
