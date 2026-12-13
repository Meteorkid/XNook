import Foundation
import Observation

/// 草稿只跟随当前小岛，收起面板或切换类型不会丢失，也不把未提交的内容写入偏好。
@Observable @MainActor
final class QuickCapture {
    enum Kind: CaseIterable {
        case task, note, link

        var title: String {
            switch self {
            case .task: return L10n.localized(zh: "待办", en: "Task")
            case .note: return L10n.localized(zh: "笔记", en: "Note")
            case .link: return L10n.localized(zh: "链接", en: "Link")
            }
        }
    }

    var isPresented = false { didSet { if isPresented { clearFeedback() } } }
    var kind: Kind = .task { didSet { clearFeedback() } }
    private var drafts: [Kind: String] = [:]
    @ObservationIgnored private var unconfirmedTask: (id: UUID, draft: String)?
    var linkTitle = "" { didSet { clearFeedback() } }
    var linkTaskID: UUID? { didSet { clearFeedback() } }
    private(set) var isSaving = false
    private(set) var error: String?
    private(set) var savedMessage: String?

    var text: String {
        get { drafts[kind, default: ""] }
        set { drafts[kind] = newValue; clearFeedback() }
    }

    private func clearFeedback() {
        error = nil
        savedMessage = nil
    }

    /// 也处理从普通收件箱发起的重读。保留等待期间另写的草稿。
    @discardableResult
    func reconcileTask(in inbox: PendingTaskCoordinator) -> Bool {
        guard let unconfirmedTask, inbox.pending.storageError == nil else { return false }
        self.unconfirmedTask = nil
        guard drafts[.task] == unconfirmedTask.draft else { return false }
        if kind == .task { clearFeedback() }
        guard inbox.confirmedAddition(id: unconfirmedTask.id) else { return false }
        drafts[.task] = ""
        if kind == .task { savedMessage = L10n.captureTaskAdded }
        return true
    }

    @discardableResult
    func submit(inbox: PendingTaskCoordinator, resources: FocusResourceCoordinator,
                hasMarkedText: Bool = false) async -> Bool {
        let original = text
        let value = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hasMarkedText, !isSaving, !value.isEmpty else { return false }
        let submittedKind = kind
        clearFeedback()
        isSaving = true
        defer { isSaving = false }
        let confirmation: String
        switch submittedKind {
        case .task:
            guard !inbox.isBusy, inbox.pending.storageError == nil else { return false }
            if reconcileTask(in: inbox) { return true }
            guard await inbox.add(title: value) else {
                if let id = inbox.pending.unconfirmedAdditionID { unconfirmedTask = (id, original) }
                error = inbox.message ?? L10n.inboxSaveFailed
                return false
            }
            confirmation = L10n.captureTaskAdded
        case .note:
            let firstLine = value.prefix { !$0.isNewline }
            guard saveNote(in: resources.notes, title: String(firstLine.prefix(60)), content: original) else { return false }
            confirmation = L10n.localized(zh: "已保存笔记", en: "Note saved")
        case .link:
            guard let link = LinkedTaskURL.make(urlString: value, title: linkTitle) else {
                error = L10n.flowInvalidWebLink
                return false
            }
            if let target = linkTaskID {
                guard resources.manager.activeSession?.id == target else {
                    error = L10n.captureTaskChanged
                    return false
                }
                guard resources.addTaskURL(urlString: link.urlString, title: link.title, to: target) else {
                    error = resources.errorMessage ?? L10n.flowStorageWriteError
                    return false
                }
                confirmation = L10n.localized(zh: "已关联到当前任务", en: "Linked to this task")
            } else {
                guard saveNote(in: resources.notes, title: link.title, content: link.urlString) else { return false }
                confirmation = L10n.localized(zh: "链接已保存到笔记", en: "Link saved to Notes")
            }
            linkTitle = ""
        }
        // 异步写入期间可能已经开始输入下一条。
        if drafts[submittedKind] == original {
            drafts[submittedKind] = ""
            if kind == submittedKind { savedMessage = confirmation }
        }
        return true
    }

    private func saveNote(in notes: NotesManager, title: String, content: String) -> Bool {
        guard notes.captureNote(title: title, content: content) else {
            error = notes.storageErrorMessage ?? L10n.notesSaveFailed
            return false
        }
        return true
    }
}

extension L10n {
    static var quickCapture: String { localized(zh: "快速记录", en: "Quick capture") }
    static var captureTaskAdded: String { localized(zh: "已添加到待办", en: "Added to inbox") }
    static var captureTaskChanged: String {
        localized(zh: "目标任务已变更，请重新选择保存位置。", en: "The task changed. Select a destination again.")
    }
}
