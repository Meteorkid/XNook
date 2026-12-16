import XCTest
@testable import XNook

@MainActor
final class PanelLayoutSharingTests: XCTestCase {
    private let suite = "XNookTests.LayoutShare.\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var media: PanelLayoutConfiguration { PanelLayoutTemplate.media.configuration }
    private var focus: PanelLayoutConfiguration { PanelLayoutTemplate.focus.configuration }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try await super.tearDown()
    }

    func testImportPreviewAndCancelDoNotWriteThenExplicitAddAndApplyAndRestartAndUndo() async throws {
        let store = PanelLayoutStore(defaults: defaults)
        let library = PanelLayoutProfileStore(defaults: defaults)
        let original = store.configuration
        let session = PanelLayoutLibrarySession(currentLayout: original, store: library)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let file = PanelLayoutPackage(name: "分享方案", author: "Demo", configuration: media)
        try file.encoded().write(to: url)
        await session.importFile(url, store: library)
        guard case .preview(let preview, true) = session.detail else { return XCTFail("应先预览文件") }
        XCTAssertEqual(preview, file)
        session.detail = nil
        session.addPreview(store: library)
        XCTAssertTrue(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
        session.showPreview(file, fromFile: false, store: library)
        session.addPreview(store: library)
        XCTAssertEqual(library.profiles.count, 1)
        XCTAssertEqual(session.configuration(in: library), media)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
        XCTAssertNil(store.availableUndo)
        var closed = false
        session.requestApply(store: library, currentLayout: original, hasUnsavedChanges: false,
                             onApply: { try store.apply($0, replacingSignature: original.signature) },
                             onClose: { closed = true })
        XCTAssertTrue(closed)
        let reopened = PanelLayoutStore(defaults: defaults)
        XCTAssertEqual(reopened.configuration, media)
        let undo = try XCTUnwrap(reopened.availableUndo)
        try reopened.restore(undo)
        XCTAssertEqual(reopened.configuration, original)
        XCTAssertFalse(reopened.hasSavedConfiguration)
        XCTAssertNil(reopened.availableUndo)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
        XCTAssertEqual(PanelLayoutProfileStore(defaults: defaults).profiles.first?.name, "分享方案")
    }

    func testDuplicateNamesAndIdenticalLayoutsAcrossWindowsNeverOverwrite() throws {
        let first = PanelLayoutProfileStore(defaults: defaults)
        let second = PanelLayoutProfileStore(defaults: defaults)
        let longName = String(repeating: "字", count: 40)
        let saved = try first.saveNew(configuration: focus, name: longName)
        let session = PanelLayoutLibrarySession(currentLayout: focus, store: first, startInGallery: true)
        let file = PanelLayoutPackage(name: longName, configuration: media)
        session.showPreview(file, fromFile: true, store: first)
        XCTAssertEqual(session.importName.count, 40)
        XCTAssertTrue(session.importName.hasSuffix(" (2)"))
        let other = try second.saveNew(configuration: media, name: "Elsewhere")
        session.addPreview(store: first)
        XCTAssertEqual(session.selection, .saved(other.id))
        XCTAssertEqual(session.section, .library)
        XCTAssertEqual(first.profiles, [saved, other])
        var reordered = media
        reordered.items.reverse()
        let reused = try first.addSharedLayout(reordered, name: "Third copy")
        XCTAssertEqual(reused.id, other.id)
        XCTAssertEqual(first.profiles.count, 2)
    }

    func testNameConflictRetainsDraftAndInvalidLibraryDoesNotGetOverwritten() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let session = PanelLayoutLibrarySession(currentLayout: media, store: library)
        let existing = try library.saveNew(configuration: focus, name: "Test")
        session.showPreview(PanelLayoutPackage(name: "test", configuration: media), fromFile: true, store: library)
        XCTAssertEqual(session.importName, "test (2)")
        session.importName = "Test"
        session.addPreview(store: library)
        XCTAssertNotNil(session.detail)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(session.importName, "Test")
        XCTAssertEqual(library.profiles, [existing])
        let broken = Data("invalid".utf8)
        defaults.set(broken, forKey: PanelLayoutProfileStore.storageKey)
        session.importName = "Unique"
        session.addPreview(store: library)
        XCTAssertNotNil(session.detail)
        XCTAssertEqual(defaults.data(forKey: PanelLayoutProfileStore.storageKey), broken)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
    }

    func testPreviewFromOtherWindowCannotChangeWhichSavedLayoutIsApplied() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let original = try library.saveNew(configuration: media, name: "A")
        let session = PanelLayoutLibrarySession(currentLayout: media, store: library)
        try PanelLayoutProfileStore(defaults: defaults).update(id: original.id, configuration: focus)
        session.requestApply(store: library, currentLayout: media, hasUnsavedChanges: false,
                             onApply: { _ in XCTFail("不得用旧预览覆盖") }, onClose: { XCTFail("保留预览") })
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(library.profiles.first?.configuration, focus)
    }

    func testDeletionDuringDraftConfirmationKeepsUnsavedWork() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let saved = try library.saveNew(configuration: media, name: "Media")
        let session = PanelLayoutLibrarySession(currentLayout: focus, store: library)
        session.selection = .saved(saved.id)
        session.requestApply(store: library, currentLayout: focus, hasUnsavedChanges: true,
                             onApply: { _ in XCTFail("等待确认") }, onClose: { XCTFail("等待确认") })
        XCTAssertNotNil(session.pendingAction)
        try PanelLayoutProfileStore(defaults: defaults).delete(id: saved.id)
        session.confirmPendingAction(store: library, currentLayout: focus,
                                     onApply: { _ in XCTFail("不能载入已删除的方案") }, onClose: { XCTFail("应保留草稿") })
        XCTAssertNotNil(session.errorMessage)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
    }

    func testInvalidFileLeavesCurrentDraftAndLibraryIntact() async throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let saved = try library.saveNew(configuration: media, name: "Media")
        let session = PanelLayoutLibrarySession(currentLayout: media, store: library)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("{}".utf8).write(to: url)
        await session.importFile(url, store: library)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertNil(session.detail)
        XCTAssertFalse(session.isImporting)
        XCTAssertEqual(session.selection, .saved(saved.id))
        XCTAssertEqual(library.profiles, [saved])
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
    }

    func testManualSizesSurviveRestoreButInterveningChangesInvalidateIt() throws {
        let store = PanelLayoutStore(defaults: defaults)
        var custom = media
        custom.resize(.media, columns: 12, rows: 8)
        try store.save(custom)
        try store.apply(focus, replacingSignature: custom.signature)
        let undo = try XCTUnwrap(store.availableUndo)
        try store.apply(focus, replacingSignature: focus.signature)
        XCTAssertEqual(store.availableUndo, undo)
        try store.restore(undo)
        XCTAssertEqual(store.configuration, custom)
        XCTAssertEqual(store.configuration.fitsContent, false)
        XCTAssertNil(store.availableUndo)
        try store.apply(focus, replacingSignature: custom.signature)
        let other = PanelLayoutStore(defaults: defaults)
        try other.save(media)
        XCTAssertThrowsError(try store.restore(undo))
        XCTAssertEqual(store.configuration, media)
        XCTAssertNil(store.availableUndo)
    }

    func testSelectingAnExistingPreviewNeverRecreatesDeletedOrReplacedLayout() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let other = PanelLayoutProfileStore(defaults: defaults)
        let original = try library.saveNew(configuration: media, name: "Existing")
        let session = PanelLayoutLibrarySession(currentLayout: focus, store: library)
        let package = PanelLayoutPackage(name: "Existing", configuration: media)
        session.showPreview(package, fromFile: true, store: library)
        try other.update(id: original.id, configuration: focus)
        session.addPreview(store: library, selecting: original)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertEqual(library.profiles, other.profiles)
        XCTAssertEqual(library.profiles.count, 1)
        let updated = try XCTUnwrap(library.profiles.first)
        session.showPreview(PanelLayoutPackage(name: "Existing", configuration: focus), fromFile: true, store: library)
        try other.delete(id: updated.id)
        session.addPreview(store: library, selecting: updated)
        XCTAssertNotNil(session.detail)
        XCTAssertNotNil(session.errorMessage)
        XCTAssertTrue(PanelLayoutProfileStore(defaults: defaults).profiles.isEmpty)
    }

    func testConfirmationDoesNotReplaceOrDeleteANewerProfile() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let original = try library.saveNew(configuration: media, name: "Before")
        let session = PanelLayoutLibrarySession(currentLayout: media, store: library)
        let other = PanelLayoutProfileStore(defaults: defaults)
        try other.update(id: original.id, configuration: focus)
        for action in [PanelLayoutLibrarySession.PendingAction.delete(original), .update(original)] {
            session.confirmPendingAction(action, store: library, currentLayout: media,
                                         onApply: { _ in XCTFail() }, onClose: { XCTFail() })
            XCTAssertNotNil(session.errorMessage)
            XCTAssertEqual(PanelLayoutProfileStore(defaults: defaults).profiles, other.profiles)
        }
    }

    func testStaggeredRowsExplainHeightFallback() throws {
        var layout = focus
        let notesIndex = try XCTUnwrap(layout.items.firstIndex { $0.id == .notes })
        layout.items[notesIndex].row = 1
        let recentIndex = try XCTUnwrap(layout.items.firstIndex { $0.id == .recentTasks })
        layout.items[recentIndex].row = 5
        try layout.validate()
        XCTAssertNotEqual(layout.layoutHeightDescription, focus.layoutHeightDescription)
        let frames = PanelGridGeometry.contentFittedFrames(for: layout, width: 784, measuredHeights: [.notes: 50])
        XCTAssertEqual(frames, PanelGridGeometry.frames(for: layout, width: 784))
    }

    func testRemovingAJustSelectedSharedLayoutClearsItsSelectionMessage() throws {
        let library = PanelLayoutProfileStore(defaults: defaults)
        let session = PanelLayoutLibrarySession(currentLayout: media, store: library)
        session.showPreview(PanelLayoutPackage(name: "Saved QA", configuration: focus), fromFile: true, store: library)
        session.addPreview(store: library)
        let saved = try XCTUnwrap(library.profiles.first)
        XCTAssertTrue(session.statusMessage?.contains(saved.name) == true)
        session.confirmPendingAction(.delete(saved), store: library, currentLayout: media,
                                     onApply: { _ in XCTFail() }, onClose: { XCTFail() })
        XCTAssertNil(session.statusMessage)
        XCTAssertTrue(library.profiles.isEmpty)
        XCTAssertNil(defaults.object(forKey: PanelLayoutStore.storageKey))
    }

    func testDamagedUndoOrActiveLayoutIsNeverRestored() throws {
        let store = PanelLayoutStore(defaults: defaults)
        try store.apply(media, replacingSignature: store.configuration.signature)
        let undo = try XCTUnwrap(store.availableUndo)
        let broken = Data("broken".utf8)
        defaults.set(broken, forKey: PanelLayoutStore.undoKey)
        XCTAssertNil(store.availableUndo)
        XCTAssertThrowsError(try store.restore(undo))
        XCTAssertEqual(store.configuration, media)
        defaults.set(try JSONEncoder().encode(undo), forKey: PanelLayoutStore.undoKey)
        defaults.set(broken, forKey: PanelLayoutStore.storageKey)
        XCTAssertThrowsError(try store.restore(undo))
        XCTAssertEqual(defaults.data(forKey: PanelLayoutStore.storageKey), broken)
    }

    func testPreviewAccountsForStaggeringIntroducedOnlyByCompactReflow() throws {
        var layout = PanelLayoutTemplate.standard.configuration
        for index in layout.items.indices {
            switch layout.items[index].id {
            case .calendar: layout.items[index].rows = 6
            case .currentTask, .recentTasks: layout.items[index].isVisible = false
            default: break
            }
        }
        try layout.validate()
        XCTAssertTrue(PanelGridGeometry.mayRequireFixedHeight(layout))
        XCTAssertNotEqual(layout.layoutHeightDescription, focus.layoutHeightDescription)
        let compact = PanelGridGeometry.contentFittedFrames(for: layout, width: 624, measuredHeights: [.calendar: 50])
        XCTAssertEqual(compact, PanelGridGeometry.frames(for: layout, width: 624))
        let wide = PanelGridGeometry.contentFittedFrames(for: layout, width: 784, measuredHeights: [.calendar: 50])
        XCTAssertNotEqual(wide, PanelGridGeometry.frames(for: layout, width: 784))
    }

    func testFileLoadedInEditorOnlyCreatesUndoAfterExplicitSave() throws {
        let store = PanelLayoutStore(defaults: defaults)
        let editor = PanelLayoutEditingSession()
        let original = store.configuration
        editor.begin(from: store)
        editor.draft = media
        XCTAssertNil(store.availableUndo)
        XCTAssertEqual(store.configuration, original)
        XCTAssertTrue(editor.save(to: store))
        XCTAssertEqual(store.availableUndo?.previous, original)
        XCTAssertTrue(focus.willRevealHistory(comparedTo: media))
        XCTAssertFalse(media.willRevealHistory(comparedTo: focus))
        XCTAssertFalse(focus.willRevealHistory(comparedTo: focus))
    }
}
