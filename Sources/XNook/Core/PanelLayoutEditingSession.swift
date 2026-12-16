import Foundation
import Observation

@Observable @MainActor
final class PanelLayoutEditingSession {
    private(set) var isEditing = false
    var draft: PanelLayoutConfiguration = .factoryDefault
    private(set) var errorMessage: String?
    private var baseSignature: String?

    var hasChanges: Bool { isEditing && draft.signature != baseSignature }

    func begin(from store: PanelLayoutStore) {
        guard !isEditing else { return }
        store.reload()
        guard store.canEdit else { errorMessage = store.loadError; return }
        draft = store.configuration
        baseSignature = store.configuration.signature
        errorMessage = nil
        isEditing = true
    }

    func cancel() {
        isEditing = false
        baseSignature = nil
        errorMessage = nil
    }

    func restoreDefault() { draft = .factoryDefault }

    @discardableResult
    func save(to store: PanelLayoutStore) -> Bool {
        guard isEditing, let baseSignature else { return false }
        guard hasChanges else {
            // 查看后完成不应把默认布局固化为自定义网格；只刷新可能来自其他窗口的变化。
            store.reload()
            cancel()
            return true
        }
        do {
            try store.apply(draft, replacingSignature: baseSignature)
            cancel()
            return true
        } catch PanelLayoutError.changedSincePreview {
            errorMessage = L10n.localized(zh: "布局已在其他窗口改变，请取消后重新编辑。", en: "The layout changed in another window. Cancel and edit again.")
            return false
        } catch {
            errorMessage = store.loadError ?? error.localizedDescription
            return false
        }
    }
}
