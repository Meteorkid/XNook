import XCTest
@testable import XNook

@MainActor
final class MediaManagerTests: XCTestCase {

    // MARK: - MediaInfoFetchGate

    func testTimedOutInfoFetchAllowsNextRequestAndRejectsStaleResult() throws {
        var gate = MediaInfoFetchGate()
        let firstRequest = try XCTUnwrap(gate.begin())
        XCTAssertNil(gate.begin())

        XCTAssertTrue(gate.timeout(requestID: firstRequest))
        let secondRequest = try XCTUnwrap(gate.begin())

        XCTAssertFalse(gate.timeout(requestID: firstRequest))
        XCTAssertFalse(gate.finish(requestID: firstRequest))
        XCTAssertTrue(gate.finish(requestID: secondRequest))
        XCTAssertFalse(gate.isInFlight)
    }

    // MARK: - shouldSyncLyrics

    func testEnablingLyricsRefreshesUnchangedTrack() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "Song",
            artist: "Artist",
            album: "Album",
            duration: 180,
            isEnabled: true,
            previousTitle: "Song",
            previousArtist: "Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: false
        )
        XCTAssertTrue(shouldSync)
    }

    func testDisablingLyricsTriggersSync() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "Song",
            artist: "Artist",
            album: "Album",
            duration: 180,
            isEnabled: false,
            previousTitle: "Song",
            previousArtist: "Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: true
        )
        XCTAssertTrue(shouldSync)
    }

    func testTitleChangeTriggersSync() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "New Song",
            artist: "Artist",
            album: "Album",
            duration: 180,
            isEnabled: true,
            previousTitle: "Old Song",
            previousArtist: "Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: true
        )
        XCTAssertTrue(shouldSync)
    }

    func testArtistChangeTriggersSync() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "Song",
            artist: "New Artist",
            album: "Album",
            duration: 180,
            isEnabled: true,
            previousTitle: "Song",
            previousArtist: "Old Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: true
        )
        XCTAssertTrue(shouldSync)
    }

    func testNoChangeSkipsSync() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "Song",
            artist: "Artist",
            album: "Album",
            duration: 180,
            isEnabled: true,
            previousTitle: "Song",
            previousArtist: "Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: true
        )
        XCTAssertFalse(shouldSync)
    }

    func testEmptyTitleStillTriggersOnFirstFetch() {
        let shouldSync = MediaManager.shouldSyncLyrics(
            title: "",
            artist: "",
            album: "",
            duration: nil,
            isEnabled: false,
            previousTitle: "Song",
            previousArtist: "Artist",
            previousAlbum: "Album",
            previousDuration: 180,
            wasEnabled: true
        )
        XCTAssertTrue(shouldSync)
    }

    func testAlbumChangeTriggersSync() {
        XCTAssertTrue(
            MediaManager.shouldSyncLyrics(
                title: "Song",
                artist: "Artist",
                album: "Deluxe",
                duration: 180,
                isEnabled: true,
                previousTitle: "Song",
                previousArtist: "Artist",
                previousAlbum: "Original",
                previousDuration: 180,
                wasEnabled: true
            )
        )
    }

    func testDurationArrivalTriggersLyricsRefresh() {
        XCTAssertTrue(
            MediaManager.shouldSyncLyrics(
                title: "Song",
                artist: "Artist",
                album: "Album",
                duration: 180,
                isEnabled: true,
                previousTitle: "Song",
                previousArtist: "Artist",
                previousAlbum: "Album",
                previousDuration: nil,
                wasEnabled: true
            )
        )
    }

    func testAlbumChangeResetsTrackIdentity() {
        XCTAssertTrue(
            MediaManager.hasTrackIdentityChanged(
                title: "Song",
                artist: "Artist",
                album: "Deluxe",
                previousTitle: "Song",
                previousArtist: "Artist",
                previousAlbum: "Original"
            )
        )
    }

    func testLyricTimelineRequiresPlayingStateAndLyrics() {
        // 没有歌词时不推进
        XCTAssertFalse(
            MediaManager.shouldAdvanceLyricTimeline(
                isPlaying: true,
                lyricsEnabled: true,
                hasLyrics: false,
                hasAuthoritativePlaybackPosition: true
            )
        )
        // 暂停时不推进
        XCTAssertFalse(
            MediaManager.shouldAdvanceLyricTimeline(
                isPlaying: false,
                lyricsEnabled: true,
                hasLyrics: true,
                hasAuthoritativePlaybackPosition: true
            )
        )
        // 关闭歌词时不推进
        XCTAssertFalse(
            MediaManager.shouldAdvanceLyricTimeline(
                isPlaying: true,
                lyricsEnabled: false,
                hasLyrics: true,
                hasAuthoritativePlaybackPosition: true
            )
        )
        // 有歌词 + 权威位置：推进
        XCTAssertTrue(
            MediaManager.shouldAdvanceLyricTimeline(
                isPlaying: true,
                lyricsEnabled: true,
                hasLyrics: true,
                hasAuthoritativePlaybackPosition: true
            )
        )
        // 没有权威位置：不推进。timer 的外推基准此时是陈旧的，
        // 继续推进只会让误差单调累积且永不校准，同时 20Hz timer 持续空转耗电。
        XCTAssertFalse(
            MediaManager.shouldAdvanceLyricTimeline(
                isPlaying: true,
                lyricsEnabled: true,
                hasLyrics: true,
                hasAuthoritativePlaybackPosition: false
            )
        )
    }

    // MARK: - compensatedElapsedTime

    func testCompensatedElapsedTimeAddsFetchLatency() {
        let sampledAt = Date(timeIntervalSince1970: 1000)
        let now = Date(timeIntervalSince1970: 1000.8) // AppleScript 链路耗时 0.8s
        XCTAssertEqual(
            MediaManager.compensatedElapsedTime(
                position: 30,
                sampledAt: sampledAt,
                now: now,
                playbackRate: 1.0
            ),
            30.8,
            accuracy: 0.0001
        )
    }

    func testCompensatedElapsedTimeIgnoresLatencyWhenPaused() {
        let sampledAt = Date(timeIntervalSince1970: 1000)
        let now = Date(timeIntervalSince1970: 1001)
        XCTAssertEqual(
            MediaManager.compensatedElapsedTime(
                position: 30,
                sampledAt: sampledAt,
                now: now,
                playbackRate: 0
            ),
            30
        )
    }

    func testCompensatedElapsedTimeClampsClockSkew() {
        // 时钟回拨等异常导致采样时刻晚于当前时刻时，不允许时间轴倒退
        let sampledAt = Date(timeIntervalSince1970: 1002)
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(
            MediaManager.compensatedElapsedTime(
                position: 30,
                sampledAt: sampledAt,
                now: now,
                playbackRate: 1.0
            ),
            30
        )
    }

    // MARK: - formatTime

    func testFormatTimeZero() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(0), "0:00")
    }

    func testFormatTimeSeconds() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(45), "0:45")
    }

    func testFormatTimeMinutes() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(120), "2:00")
    }

    func testFormatTimeMinutesAndSeconds() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(125), "2:05")
    }

    func testFormatTimeLargeDuration() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(3661), "61:01")
    }

    func testFormatTimeFractionalSecondsTruncated() {
        let manager = MediaManager(startMonitoring: false)
        XCTAssertEqual(manager.formatTime(90.7), "1:30")
    }
}
