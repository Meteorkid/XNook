import SwiftUI
import UniformTypeIdentifiers

/// 文件托盘 Widget 视图
struct TrayWidgetView: View {
    @Bindable var trayManager: TrayManager
    var isDetail = false
    var onShowAll: (() -> Void)?
    var availableHeight: CGFloat? = nil
    var onFileDrop: (([NSItemProvider]) -> Bool)? = nil
    var onInteractionChanged: ((Bool) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage("reduceMotion") private var reduceMotion = false
    @State private var showAllFiles = false
    private var motion: Animation? { reduceMotion || systemReduceMotion ? nil : .easeInOut(duration: 0.2) }
    private let overviewFileLimit = 2

    /// 当前显示的文件列表
    private var displayFiles: ArraySlice<TrayManager.TrayFile> {
        let maxVisible = (isDetail || showAllFiles) ? trayManager.files.count : overviewLimit
        return trayManager.files.prefix(maxVisible)
    }

    private var overviewLimit: Int {
        GridWidgetContentLayout.rowLimit(height: availableHeight,
            reserved: 36 + (statusMessage == nil ? 0 : 22), rowHeight: 44, maximum: overviewFileLimit)
    }

    /// 是否有更多文件未显示
    private var hasMoreFiles: Bool {
        trayManager.files.count > overviewLimit && !showAllFiles && !isDetail
    }

    private var statusMessage: String? {
        trayManager.issue?.message ?? (trayManager.unavailableFileCount > 0
            ? L10n.unavailableTrayFiles(trayManager.unavailableFileCount) : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 标题
            HStack(spacing: isDetail ? 3 : 6) {
                let icon = Image(systemName: "tray.full.fill")
                    .font(.system(size: 13))
                    .foregroundColor(.green)
                if isDetail {
                    fittingHeaderItem(icon)
                } else {
                    icon
                }
                Text(L10n.widgetTray)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(2)
                    .expandedPanelDebugFrame(id: "trayHeaderTitle")
                Spacer(minLength: isDetail ? 0 : 4)
                if let removed = trayManager.lastRemovedFile {
                    let undo = L10n.localized(zh: "撤销移除", en: "Undo")
                    fittingHeaderItem(fileCount)
                    Button { withAnimation(motion) { _ = trayManager.undoRemoval() } } label: {
                        ViewThatFits(in: .horizontal) {
                            Label(undo, systemImage: "arrow.uturn.backward").fixedSize()
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .frame(minWidth: 24, minHeight: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .layoutPriority(1)
                    .help(undo + " · " + removed.name)
                    .accessibilityLabel(undo + " · " + removed.name)
                    .accessibilityIdentifier("trayUndoRemoval")
                    .expandedPanelDebugFrame(id: "trayUndoRemoval")
                } else if isDetail {
                    fittingHeaderItem(fileCount)
                } else {
                    fileCount
                }
                if isDetail, let onInteractionChanged {
                    TrayDetailPinButton(onInteractionChanged: onInteractionChanged)
                        .buttonStyle(.plain)
                        .layoutPriority(2)
                }
            }
            .frame(minHeight: 24)

            if let statusMessage {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.circle")
                    Text(statusMessage)
                        .lineLimit(isDetail || availableHeight == nil ? nil : 1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(statusMessage)
                    Button { trayManager.loadFiles() } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.reloadTray)
                    .accessibilityLabel(L10n.reloadTray)
                }
                .font(.system(size: 11))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            if trayManager.files.isEmpty {
                Group {
                    if isDetail || availableHeight == nil {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(Color.green.opacity(0.1))
                                    .frame(width: 40, height: 40)
                                Image(systemName: "tray")
                                    .font(.system(size: 18))
                                    .foregroundColor(.green)
                            }
                            Text(L10n.dropFilesHere)
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Label(L10n.dropFilesHere, systemImage: "tray")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .expandedPanelDebugFrame(id: "expandedPanelTrayDropZone")
            } else {
                fileList
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $trayManager.isDropTargeted) { providers in
            onFileDrop?(providers) ?? trayManager.handleDrop(providers)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(trayManager.isDropTargeted ? Color.green.opacity(0.6) : Color.clear, lineWidth: 2)
                .allowsHitTesting(false)
        )
    }

    // 窄面板优先保留标题和操作按钮，只有装饰图标与计数可以让位。
    private func fittingHeaderItem(_ item: some View) -> some View {
        ViewThatFits(in: .horizontal) {
            item.fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private var fileCount: some View {
        Text(L10n.fileCount(trayManager.files.count + trayManager.unavailableFileCount))
            .font(.system(size: 11))
            .foregroundColor(.secondary)
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(displayFiles) { file in
                fileRow(file: file)
                    .expandedPanelDebugFrame(id: "expandedPanelTrayFile-\(file.id.uuidString)")
            }

            if !isDetail && !showAllFiles && (onShowAll != nil || hasMoreFiles) {
                Button {
                    if let onShowAll { onShowAll() }
                    else { withAnimation(motion) { showAllFiles = true } }
                } label: {
                    Text(onShowAll != nil ? L10n.panelOpenAllFiles : L10n.showAllFiles(trayManager.files.count - overviewLimit))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .expandedPanelDebugFrame(id: "expandedPanelTrayShowAll")
            }

            if showAllFiles && !isDetail && trayManager.files.count > overviewLimit {
                Button {
                    withAnimation(motion) { showAllFiles = false }
                } label: {
                    Text(L10n.collapseFiles)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 文件行

    private func fileRow(file: TrayManager.TrayFile) -> some View {
        HStack(spacing: 6) {
            // 文件图标
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.green.opacity(0.15))
                    .frame(width: 24, height: 24)
                Image(systemName: file.icon)
                    .font(.system(size: 11))
                    .foregroundColor(.green)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(file.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .foregroundColor(.primary)

                Text(TrayManager.formatFileSize(file.size))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 删除按钮
            Button(action: { withAnimation(motion) { trayManager.removeFile(file) } }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.removeFile)
            .accessibilityLabel(L10n.removeFile)
            .expandedPanelDebugFrame(id: "expandedPanelTrayRemove-\(file.id.uuidString)")

            // 打开按钮
            Button(action: { trayManager.openFile(file) }) {
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.openFile)
            .accessibilityLabel(L10n.openFile)
            .expandedPanelDebugFrame(id: "expandedPanelTrayOpen-\(file.id.uuidString)")
        }
        .padding(.horizontal, isDetail ? 6 : 0)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(isDetail ? 0.05 : 0))
        .cornerRadius(6)
        .contentShape(Rectangle())
        .contextMenu { fileContextMenu(file: file) }
        .onTapGesture { trayManager.openFile(file) }
        .onDrag { provider(for: file) }
    }

    // MARK: - 拖出文件（复制）

    private func provider(for file: TrayManager.TrayFile) -> NSItemProvider {
        let provider = NSItemProvider()
        guard let result = file.resolveURL() else { return provider }
        // 直接注册 URL：Finder 和其他应用通过系统 pasteboard 复制文件
        provider.registerObject(result.url as NSURL, visibility: .all)
        return provider
    }

    // MARK: - 右键菜单

    @ViewBuilder
    private func fileContextMenu(file: TrayManager.TrayFile) -> some View {
        Button(L10n.openFile) { trayManager.openFile(file) }
        Button(L10n.revealInFinder) { trayManager.revealInFinder(file) }
        Button(L10n.copyToClipboard) { trayManager.copyToClipboard(file) }
        Divider()
        Button(L10n.removeFile) { withAnimation(motion) { trayManager.removeFile(file) } }
    }

}

/// 图钉只在当前托盘详情存活，文件增删和撤销不改变它的状态。
struct TrayDetailPinButton: View {
    let onInteractionChanged: (Bool) -> Void
    @State private var isPinned = false

    var body: some View {
        let action = isPinned
            ? L10n.localized(zh: "恢复自动收起", en: "Resume auto-hide")
            : L10n.localized(zh: "本次保持文件托盘展开", en: "Keep the tray open until you leave this page")
        Button {
            isPinned.toggle()
            onInteractionChanged(isPinned)
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 24)
                .background(isPinned ? Color.accentColor.opacity(0.16) : .clear, in: Circle())
                .contentShape(Rectangle())
        }
        .help(action)
        .accessibilityLabel(action)
        .accessibilityValue(isPinned
            ? L10n.localized(zh: "已固定", en: "Pinned")
            : L10n.localized(zh: "自动收起", en: "Auto-hide"))
        .accessibilityIdentifier("trayKeepOpen")
        .expandedPanelDebugFrame(id: "trayKeepOpen")
        .onDisappear {
            guard isPinned else { return }
            isPinned = false
            onInteractionChanged(false)
        }
    }
}

#if !XNOOK_DISABLE_PREVIEWS
#Preview {
    TrayWidgetView(trayManager: TrayManager())
        .background(Color.black)
}
#endif
