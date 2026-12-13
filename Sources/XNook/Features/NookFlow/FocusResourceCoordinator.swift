import AppKit
import Observation

/// 协调笔记文件与任务快照，不以删除笔记补偿另一存储的写入失败。
@Observable @MainActor
final class FocusResourceCoordinator {
    let manager: FocusSessionManager
    let notes: NotesManager
    let tray: TrayManager
    private(set) var errorMessage: String?
    private(set) var fileDrop: FileDrop?

    struct FileDrop: Identifiable {
        let id = UUID()
        let taskID: UUID
        let taskTitle: String
        var files: [TrayManager.TrayFile] = []
        var error: String?
    }

    private var pendingCreatedNotes: [UUID: UUID] = [:]
    private let resolveBookmark: (Data) -> (url: URL, isStale: Bool)?
    private let makeBookmark: (URL) throws -> Data
    private let openURL: (URL) -> Bool
    private let isReachable: (URL) -> Bool
    private let startAccess: (URL) -> Bool
    private let stopAccess: (URL) -> Void

    init(
        manager: FocusSessionManager,
        notes: NotesManager,
        tray: TrayManager,
        resolveBookmark: @escaping (Data) -> (url: URL, isStale: Bool)? = TrayManager.TrayFile.resolveBookmark,
        makeBookmark: @escaping (URL) throws -> Data = {
            try $0.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        },
        openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        isReachable: @escaping (URL) -> Bool = { (try? $0.checkResourceIsReachable()) == true },
        startAccess: @escaping (URL) -> Bool = { $0.startAccessingSecurityScopedResource() },
        stopAccess: @escaping (URL) -> Void = { $0.stopAccessingSecurityScopedResource() }
    ) {
        self.manager = manager
        self.notes = notes
        self.tray = tray
        self.resolveBookmark = resolveBookmark
        self.makeBookmark = makeBookmark
        self.openURL = openURL
        self.isReachable = isReachable
        self.startAccess = startAccess
        self.stopAccess = stopAccess
    }

    func clearError() { errorMessage = nil }

    @discardableResult
    func addTaskURL(urlString: String, title: String, to sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        switch manager.addTaskURL(urlString: urlString, title: title, to: sessionID) {
        case .added:
            clearError()
            return true
        case .existing: return fail(L10n.flowWebLinkExists)
        case .invalidLink: return fail(L10n.flowInvalidWebLink)
        case .limitReached: return fail(L10n.flowWebLinkLimit)
        case .taskUnavailable: return fail(L10n.flowResourceTaskMissing)
        case .saveFailed: return fail(manager.storageError ?? L10n.flowStorageWriteError)
        }
    }

    @discardableResult
    func editTaskURL(
        _ original: LinkedTaskURL, urlString: String, title: String, in sessionID: UUID
    ) -> Bool {
        switch manager.editTaskURL(original, urlString: urlString, title: title, in: sessionID) {
        case .updated, .unchanged:
            clearError()
            return true
        case .invalidLink: return fail(L10n.flowInvalidWebLink)
        case .existing: return fail(L10n.flowWebLinkExists)
        case .linkUnavailable: return fail(L10n.flowWebLinkRemoved)
        case .taskUnavailable: return fail(L10n.flowResourceTaskMissing)
        case .conflict: return fail(L10n.flowWebLinkChanged)
        case .saveFailed: return fail(manager.storageError ?? L10n.flowStorageWriteError)
        }
    }

    @discardableResult
    func openTaskURL(id: UUID, in sessionID: UUID) -> Bool {
        guard let session = manager.session(id: sessionID),
              let link = session.taskURLs.first(where: { $0.id == id }),
              let url = link.validatedURL, openURL(url) else { return fail(L10n.flowWebLinkUnavailable) }
        clearError()
        return true
    }

    @discardableResult
    func unlinkTaskURL(id: UUID, from sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        return finish(manager.unlinkTaskURL(id: id, from: sessionID))
    }

    @discardableResult
    func setTimeBudget(minutes: Int?, in sessionID: UUID) -> Bool {
        guard let session = writableSession(id: sessionID) else { return false }
        guard !session.isEnded else { return fail(L10n.flowBudgetHistoryReadOnly) }
        if let minutes, !(1...1440).contains(minutes) { return fail(L10n.flowBudgetInvalid) }
        return finish(manager.setTimeBudget(minutes: minutes, for: sessionID))
    }

    @discardableResult
    func openNote(in sessionID: UUID) -> Bool {
        guard let session = manager.session(id: sessionID) else { return fail(L10n.flowResourceTaskMissing) }
        guard let link = session.linkedNote, notes.notes.contains(where: { $0.id == link.id }) else {
            return fail(L10n.flowNoteUnavailable)
        }
        guard notes.selectNote(id: link.id) else {
            return fail(notes.storageErrorMessage ?? L10n.flowResourceNoteUnsaved)
        }
        clearError()
        return true
    }

    @discardableResult
    func createNote(in sessionID: UUID) -> Bool {
        guard let session = writableSession(id: sessionID) else { return false }
        if let linked = session.linkedNote, notes.notes.contains(where: { $0.id == linked.id }) {
            return openNote(in: sessionID)
        }
        let note: NotesManager.Note
        if let pendingID = pendingCreatedNotes[sessionID], let pending = notes.notes.first(where: { $0.id == pendingID }) {
            note = pending
        } else {
            guard let created = notes.createNote(title: session.title, content: "", isMarkdown: true) else {
                return fail(notes.storageErrorMessage ?? L10n.flowNoteCreationFailed)
            }
            note = created
            pendingCreatedNotes[sessionID] = note.id
        }
        // createNote会保留写失败的草稿，返回值本身不能作为保存成功的证据。
        guard notes.flushPendingChanges(), notes.selectNote(id: note.id) else {
            return fail(notes.storageErrorMessage ?? L10n.flowResourceNoteUnsaved)
        }
        guard manager.setLinkedNote(LinkedNote(id: note.id, title: note.title), for: sessionID) else {
            return fail(L10n.flowResourceNoteKept)
        }
        pendingCreatedNotes.removeValue(forKey: sessionID)
        clearError()
        return true
    }

    @discardableResult
    func linkNote(id noteID: UUID, to sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        guard let note = notes.notes.first(where: { $0.id == noteID }) else { return fail(L10n.flowNoteUnavailable) }
        guard !notes.isStorageReadOnly, notes.flushPendingChanges() else {
            return fail(notes.storageErrorMessage ?? L10n.flowResourceNoteUnsaved)
        }
        let saved = manager.setLinkedNote(LinkedNote(id: note.id, title: note.title), for: sessionID)
        if saved { pendingCreatedNotes.removeValue(forKey: sessionID) }
        return finish(saved)
    }

    @discardableResult
    func unlinkNote(in sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        return finish(manager.setLinkedNote(nil, for: sessionID))
    }

    @discardableResult
    func linkTrayFiles(to sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        return finish(manager.linkFiles(tray.files.map(\.taskSnapshot), to: sessionID))
    }

    /// 用松手时的任务 ID 绑定选择。延迟返回的旧批次不能替换新选择。
    func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard fileDrop == nil else { return false }
        guard let task = manager.activeSession else { return tray.handleDrop(providers) }
        let request = FileDrop(taskID: task.id, taskTitle: task.title)
        guard tray.prepareDrop(providers, completion: { [weak self] result in
            guard let self, self.fileDrop?.id == request.id else { return }
            switch result {
            case .success(let files): self.fileDrop?.files = files
            case .failure(let issue): self.fileDrop?.error = issue.message
            }
        }) else { return false }
        fileDrop = request
        return true
    }

    var dropLinkRestriction: String? {
        guard let drop = fileDrop else { return nil }
        guard let active = manager.activeSession, active.id == drop.taskID else {
            return L10n.localized(zh: "原任务已结束或切换，可暂存到托盘。", en: "The task changed. You can still save to the tray.")
        }
        if let error = manager.storageError { return error }
        // linkFiles 支持截断整架关联。用户明确选择的一批文件则必须全部关联。
        let remaining = max(0, FocusSessionManager.linkedFileLimit - active.linkedFiles.count)
        guard drop.files.count <= remaining else {
            return L10n.localized(zh: "任务还可关联 \(remaining) 个文件。请减少数量或暂存到托盘。",
                                  en: "Room for \(remaining) more files. Drop fewer files or save to the tray.")
        }
        return nil
    }

    enum DropDestination { case tray, currentTask }

    @discardableResult
    func commitDrop(id: UUID, to destination: DropDestination) -> Bool {
        guard let drop = fileDrop, drop.id == id, !drop.files.isEmpty else { return false }
        switch destination {
        case .tray:
            guard tray.storePreparedFiles(.success(drop.files)) else {
                fileDrop?.error = tray.issue?.message ?? L10n.traySaveFailed
                return false
            }
        case .currentTask:
            guard dropLinkRestriction == nil else { return false }
            let snapshots = drop.files.map(\.taskSnapshot)
            if !manager.linkFiles(snapshots, to: drop.taskID) {
                // 写入之后也可能抛错。未核实原目的地前不允许把同批文件再送到另一处。
                guard manager.retryLoadingStorage(), let stored = manager.session(id: drop.taskID) else {
                    fileDrop?.files = []
                    fileDrop?.error = L10n.localized(zh: "无法确认保存结果，请重新读取任务资料后再试。",
                                                    en: "Could not confirm the save. Reload task resources before retrying.")
                    return false
                }
                guard snapshots.allSatisfy(stored.linkedFiles.contains) else {
                    if snapshots.contains(where: { stored.linkedFiles.contains($0) }) { fileDrop?.files = [] }
                    fileDrop?.error = L10n.flowStorageWriteError
                    return false
                }
            }
        }
        fileDrop = nil
        return true
    }

    func cancelFileDrop() { fileDrop = nil }

    @discardableResult
    func openFile(id fileID: UUID, in sessionID: UUID) -> Bool {
        guard let session = manager.session(id: sessionID) else { return fail(L10n.flowResourceTaskMissing) }
        guard let file = session.linkedFiles.first(where: { $0.id == fileID }),
              let bookmark = file.bookmarkData ?? tray.files.first(where: { $0.id == fileID })?.bookmarkData,
              let resolved = resolveBookmark(bookmark), resolved.url.isFileURL else {
            return fail(L10n.flowFileUnavailable)
        }
        let accessing = startAccess(resolved.url)
        defer { if accessing { stopAccess(resolved.url) } }
        guard isReachable(resolved.url), openURL(resolved.url) else { return fail(L10n.flowFileUnavailable) }
        clearError()
        return true
    }

    @discardableResult
    func replaceFile(id fileID: UUID, in sessionID: UUID, with url: URL) -> Bool {
        guard let session = writableSession(id: sessionID) else { return false }
        guard session.linkedFiles.contains(where: { $0.id == fileID }) else { return fail(L10n.flowFileUnavailable) }
        guard url.isFileURL else { return fail(L10n.flowFileUnavailable) }
        let accessing = startAccess(url)
        defer { if accessing { stopAccess(url) } }
        guard isReachable(url) else { return fail(L10n.flowFileUnavailable) }
        do {
            let replacement = LinkedFile(
                id: fileID, name: url.lastPathComponent, icon: TrayManager.TrayFile.iconForFile(at: url),
                bookmarkData: try makeBookmark(url)
            )
            return finish(manager.replaceLinkedFile(replacement, in: sessionID))
        } catch {
            return fail(L10n.flowResourceBookmarkFailure)
        }
    }

    @discardableResult
    func unlinkFile(id fileID: UUID, from sessionID: UUID) -> Bool {
        guard writableSession(id: sessionID) != nil else { return false }
        return finish(manager.unlinkFile(id: fileID, from: sessionID))
    }

    private func writableSession(id: UUID) -> FocusSession? {
        if let error = manager.storageError { errorMessage = error; return nil }
        guard let session = manager.session(id: id) else {
            errorMessage = L10n.flowResourceTaskMissing
            return nil
        }
        return session
    }

    private func finish(_ saved: Bool) -> Bool {
        errorMessage = saved ? nil : (manager.storageError ?? L10n.flowResourceTaskMissing)
        return saved
    }

    private func fail(_ message: String) -> Bool {
        errorMessage = message
        return false
    }
}

private extension TrayManager.TrayFile {
    var taskSnapshot: LinkedFile {
        LinkedFile(id: id, name: name, icon: icon, bookmarkData: bookmarkData)
    }
}
