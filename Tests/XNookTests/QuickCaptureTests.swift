import XCTest
@testable import XNook

@MainActor
final class QuickCaptureTests: XCTestCase {
    func testDraftsSurviveModeAndPanelChangesAndMarkedTextDoesNotSubmit() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(PendingTaskTestStorage()), focus: fixture.focus)
        await inbox.prepare()
        let capture = QuickCapture()
        capture.isPresented = true
        capture.text = "中文输入"
        await capture.submit(inbox: inbox, resources: resources, hasMarkedText: true)
        XCTAssertTrue(inbox.visibleTasks.isEmpty)
        capture.kind = .note
        capture.text = "未完成的笔记"
        capture.kind = .link
        capture.text = "https://example.org/a"
        capture.linkTitle = "资料"
        capture.isPresented = false
        capture.isPresented = true
        capture.kind = .task
        XCTAssertEqual(capture.text, "中文输入")
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertTrue(capture.text.isEmpty)
        capture.text = "下一条"
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(inbox.visibleTasks.map(\.title), ["中文输入", "下一条"])
        XCTAssertTrue(capture.isPresented)
        capture.kind = .note
        XCTAssertEqual(capture.text, "未完成的笔记")
        capture.kind = .link
        XCTAssertEqual(capture.text, "https://example.org/a")
        XCTAssertEqual(capture.linkTitle, "资料")
    }

    func testSlowTaskSaveDoesNotEraseNextDraftOrSubmitItTwice() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let gate = PendingTaskTestGate()
        let pending = PendingTaskManager(storageURL: fixture.directory.appendingPathComponent("queue.json"),
            writeData: { _, _ in await gate.wait() })
        let inbox = PendingTaskCoordinator(pending: pending, focus: fixture.focus)
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        await inbox.prepare()
        let capture = QuickCapture()
        capture.text = "First"
        let save = Task { await capture.submit(inbox: inbox, resources: resources) }
        for _ in 0..<500 where !capture.isSaving { await Task.yield() }
        XCTAssertTrue(capture.isSaving)
        capture.text = "Second"
        let repeated = await capture.submit(inbox: inbox, resources: resources)
        XCTAssertFalse(repeated)
        await gate.release()
        let result = await save.value
        XCTAssertTrue(result)
        XCTAssertEqual(inbox.visibleTasks.map(\.title), ["First"])
        XCTAssertEqual(capture.text, "Second")
        XCTAssertFalse(capture.isSaving)
    }

    func testUncertainTaskSaveMatchesOnlyItsOwnIDAfterReload() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        for mode in [PendingTaskTestStorage.WriteBehavior.failBeforeWrite, .failAfterWrite] {
            let storage = PendingTaskTestStorage()
            let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(storage), focus: fixture.focus)
            await inbox.prepare()
            await inbox.add(title: "同名待办")
            let capture = QuickCapture()
            capture.text = "同名待办"
            await storage.setBehavior(mode)
            await capture.submit(inbox: inbox, resources: resources)
            XCTAssertNotNil(capture.error)
            XCTAssertEqual(capture.text, "同名待办")
            let failedID = try XCTUnwrap(inbox.pending.unconfirmedAdditionID)
            await storage.setBehavior(.succeed)
            await inbox.retryStorage()
            XCTAssertEqual(capture.reconcileTask(in: inbox), mode == .failAfterWrite)
            XCTAssertEqual(inbox.visibleTasks.contains(where: { $0.id == failedID }), mode == .failAfterWrite)
            await capture.submit(inbox: inbox, resources: resources)
            XCTAssertEqual(inbox.visibleTasks.count, 2)
            XCTAssertTrue(capture.text.isEmpty)
        }
    }

    func testSavingNotePreservesOpenEditorAndFailedWritesRetainDraft() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(PendingTaskTestStorage()), focus: fixture.focus)
        let file = fixture.directory.appendingPathComponent("notes.json")
        var failing = false
        let notes = NotesManager(storageURL: file, saveDelay: 30, writeData: { data, url in
            if failing { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
        })
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: notes, tray: fixture.tray)
        let current = try XCTUnwrap(notes.notes.first)
        notes.selectNote(current)
        notes.updateCurrentNoteContent("编辑器未提交的内容")
        let originalCount = notes.notes.count
        let capture = QuickCapture()
        capture.kind = .note
        let text = "会议记录\n第一项\n  保留缩进"
        capture.text = text
        failing = true
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertNotNil(capture.error)
        XCTAssertEqual(capture.text, text)
        XCTAssertEqual(notes.notes.count, originalCount)
        failing = false
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertTrue(capture.text.isEmpty)
        XCTAssertTrue(notes.isEditing)
        XCTAssertEqual(notes.currentNote?.id, current.id)
        let reloaded = NotesManager(storageURL: file)
        XCTAssertEqual(reloaded.notes.count, originalCount + 1)
        XCTAssertEqual(reloaded.notes.first?.title, "会议记录")
        XCTAssertEqual(reloaded.notes.first?.content, text)
        XCTAssertEqual(reloaded.notes.first(where: { $0.id == current.id })?.content, "编辑器未提交的内容")
    }

    func testLinkHasExplicitDestinationAndNeverFollowsASwitchedTask() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(PendingTaskTestStorage()), focus: fixture.focus)
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: fixture.notes, tray: fixture.tray)
        let capture = QuickCapture()
        capture.kind = .link
        let count = fixture.notes.notes.count
        for invalid in ["file:///tmp/example", "https://user:password@example.com", "not a link"] {
            capture.text = invalid
            await capture.submit(inbox: inbox, resources: resources)
            XCTAssertNotNil(capture.error)
            XCTAssertEqual(capture.text, invalid)
        }
        XCTAssertEqual(fixture.notes.notes.count, count)
        capture.text = "https://EXAMPLE.org:443/page"
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(fixture.notes.notes.first?.title, "example.org")
        XCTAssertEqual(fixture.notes.notes.first?.content, "https://example.org/page")
        let first = try XCTUnwrap(fixture.focus.start(title: "A"))
        capture.linkTaskID = first.id
        capture.linkTitle = "参考资料"
        capture.text = "https://example.com/info"
        XCTAssertTrue(fixture.focus.end())
        let second = try XCTUnwrap(fixture.focus.start(title: "B"))
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(capture.error, L10n.captureTaskChanged)
        XCTAssertEqual(capture.linkTitle, "参考资料")
        XCTAssertEqual(capture.text, "https://example.com/info")
        XCTAssertTrue(fixture.focus.activeSession?.taskURLs.isEmpty == true)
        XCTAssertTrue(fixture.focus.history.first?.taskURLs.isEmpty == true)
        capture.linkTaskID = second.id
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(fixture.focus.activeSession?.taskURLs.map(\.title), ["参考资料"])
        XCTAssertTrue(capture.linkTitle.isEmpty)
        XCTAssertTrue(capture.text.isEmpty)
        capture.text = "https://example.com/info"
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(capture.error, L10n.flowWebLinkExists)
        XCTAssertFalse(capture.text.isEmpty)
        XCTAssertEqual(fixture.notes.notes.count, count + 1)
    }

    func testFailedStandaloneNoteIsRetriedOnlyInCapture() async throws {
        let fixture = try WorkflowPreviewFixture(historyCount: 0, trayFileCount: 0)
        defer { fixture.cleanUp() }
        let inbox = PendingTaskCoordinator(pending: await pendingTaskManagerFixture(PendingTaskTestStorage()), focus: fixture.focus)
        var failing = true
        let notes = NotesManager(storageURL: fixture.directory.appendingPathComponent("notes.json"), writeData: { data, url in
            if failing { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
        })
        let resources = FocusResourceCoordinator(manager: fixture.focus, notes: notes, tray: fixture.tray)
        let capture = QuickCapture()
        capture.kind = .note
        capture.text = "仅保留在录入框"
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(capture.error, L10n.notesSaveFailed)
        XCTAssertEqual(capture.text, "仅保留在录入框")
        XCTAssertNil(notes.storageErrorMessage)
        XCTAssertFalse(notes.isEditing)
        failing = false
        await capture.submit(inbox: inbox, resources: resources)
        XCTAssertEqual(notes.notes.filter { $0.title == "仅保留在录入框" }.count, 1)
        XCTAssertTrue(capture.text.isEmpty)
        XCTAssertNil(capture.error)
    }
}
