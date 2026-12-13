import SwiftUI

/// 由小岛宿主展示，隐藏文件托盘组件时也能从收起的小岛完成选择。
struct FileDropChoiceView: View {
    let resources: FocusResourceCoordinator

    var body: some View {
        if let drop = resources.fileDrop {
            let restriction = resources.dropLinkRestriction
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L10n.localized(zh: "选择文件去向", en: "Choose a destination")).font(.headline)
                    Spacer()
                    Button(L10n.localized(zh: "取消", en: "Cancel")) { resources.cancelFileDrop() }
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("dropCancel")
                        .expandedPanelDebugFrame(id: "dropCancel")
                }
                if let first = drop.files.first {
                    HStack(spacing: 6) {
                        Image(systemName: first.icon)
                        Text(first.name).lineLimit(1).truncationMode(.middle)
                            .help(drop.files.map(\.name).joined(separator: "\n"))
                        if drop.files.count > 1 {
                            Text(L10n.fileCount(drop.files.count)).fixedSize()
                        }
                    }
                    .foregroundStyle(.secondary)
                    .font(.callout)
                    destination(title: L10n.localized(zh: "暂存到托盘", en: "Save to file tray"),
                                icon: "tray", id: "dropToTray") {
                        resources.commitDrop(id: drop.id, to: .tray)
                    }
                    destination(title: L10n.localized(zh: "仅关联当前任务", en: "Link only to current task"),
                                icon: "paperclip", subtitle: drop.taskTitle, id: "dropToTask") {
                        resources.commitDrop(id: drop.id, to: .currentTask)
                    }
                    .disabled(restriction != nil)
                } else if drop.error == nil {
                    ProgressView(L10n.localized(zh: "正在读取文件…", en: "Reading files…"))
                        .controlSize(.small)
                }
                if let message = drop.error ?? restriction {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .expandedPanelDebugFrame(id: "dropMessage")
                }
            }
            .padding(16)
            .frame(width: 300)
            .expandedPanelDebugFrame(id: "dropChoice")
        }
    }

    private func destination(title: String, icon: String, subtitle: String? = nil,
                             id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(subtitle)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(id)
        .expandedPanelDebugFrame(id: id)
    }
}
