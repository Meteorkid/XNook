import SwiftUI

/// 可独立嵌入网格的当前任务与最近任务；资源打开由父视图协调各 Manager。
struct FocusSessionView: View {
    enum Section: Equatable {
        case combined
        case currentTask
        case recentTasks

        var includesCurrentTask: Bool { self != .recentTasks }

        func includesHistory(showHistory: Bool, hasHistory: Bool) -> Bool {
            self == .recentTasks || (self == .combined && showHistory && hasHistory)
        }
    }

    @FocusState private var titleFocused: Bool
    @State private var taskTitle = ""
    @State private var isHistoryPresented = false
    @State private var isFilesPresented = false
    @State private var selectedHistoryID: UUID?
    @State private var selectedResourceID: UUID?
    @State private var resourceError: String?
    @State private var linkSessionID: UUID?
    @State private var isEditingLink = false
    @State private var isFeedbackPresented = false
    @State private var isInboxPresented = false
    @State private var isEditingResourceNote = false
    @State private var isEditingResourceLink = false

    let manager: FocusSessionManager
    let historyDisplayLimit: Int
    let trayFileCount: Int
    let onCreateLinkedNote: () -> Bool
    let onLinkTrayFiles: () -> Void
    let onEndSession: () -> Void
    let showHistory: Bool
    let onOpenNote: ((UUID) -> Bool)?
    let onOpenFile: ((LinkedFile) -> Bool)?
    let onInteractionChanged: (Bool) -> Void
    let section: Section
    /// 父卡片扣除自身装饰后的内容高度，包含本视图的内边距。
    let availableHeight: CGFloat?
    let inlineTaskActions: Bool
    let resources: FocusResourceCoordinator?
    let pendingTasks: PendingTaskCoordinator?
    /// 链接面板展示状态回调：展开期间父视图需要暂停面板自动收起。
    var onLinksPresentationChanged: (Bool) -> Void = { _ in }

    init(
        manager: FocusSessionManager,
        historyDisplayLimit: Int,
        trayFileCount: Int,
        onCreateLinkedNote: @escaping () -> Bool,
        onLinkTrayFiles: @escaping () -> Void,
        onEndSession: @escaping () -> Void,
        showHistory: Bool = true,
        onOpenNote: ((UUID) -> Bool)? = nil,
        onOpenFile: ((LinkedFile) -> Bool)? = nil,
        onInteractionChanged: @escaping (Bool) -> Void = { _ in },
        onLinksPresentationChanged: @escaping (Bool) -> Void = { _ in },
        section: Section = .combined,
        availableHeight: CGFloat? = nil,
        inlineTaskActions: Bool = false,
        resources: FocusResourceCoordinator? = nil,
        pendingTasks: PendingTaskCoordinator? = nil
    ) {
        self.manager = manager
        self.historyDisplayLimit = historyDisplayLimit
        self.trayFileCount = trayFileCount
        self.onCreateLinkedNote = onCreateLinkedNote
        self.onLinkTrayFiles = onLinkTrayFiles
        self.onEndSession = onEndSession
        self.showHistory = showHistory
        self.onOpenNote = onOpenNote
        self.onOpenFile = onOpenFile
        self.onInteractionChanged = onInteractionChanged
        self.onLinksPresentationChanged = onLinksPresentationChanged
        self.section = section
        self.availableHeight = availableHeight
        self.inlineTaskActions = inlineTaskActions
        self.resources = resources
        self.pendingTasks = pendingTasks
    }

    static let storageIssueHeight: CGFloat = 28
    static let defaultHistoryDisplayLimit = 3
    static let historyDisplayLimitRange = 1...5
    // 保留原尺寸估算 API 供旧调用方使用；新面板按内容测量，不限制可点击行高度。
    static let historyRowHeight: CGFloat = 15
    private static let compactRowHeight: CGFloat = 24
    private static let compactRowSpacing = IslandTokens.Spacing.inline

    static func sanitizedHistoryDisplayLimit(_ value: Int) -> Int {
        min(max(value, historyDisplayLimitRange.lowerBound), historyDisplayLimitRange.upperBound)
    }

    static func historyListHeight(for recordCount: Int) -> CGFloat {
        24 + CGFloat(max(0, recordCount)) * historyRowHeight
    }

    /// 网格已经扣除了卡片内边距。为标题和底部操作各留 24 pt，行距与实际布局一致。
    static func visibleHistoryCount(recordCount: Int, displayLimit: Int, availableHeight: CGFloat?) -> Int {
        let requestedCount = min(max(0, recordCount), sanitizedHistoryDisplayLimit(displayLimit))
        guard requestedCount > 0, let availableHeight, availableHeight.isFinite else { return requestedCount }
        let capacity = floor((availableHeight - 48) / (compactRowHeight + compactRowSpacing))
        return Int(max(1, min(CGFloat(requestedCount), capacity)))
    }

    private var hasHeightBudget: Bool { availableHeight?.isFinite == true }

    private var includesHistory: Bool {
        section.includesHistory(showHistory: showHistory, hasHistory: !manager.history.isEmpty)
    }

    private var visibleHistoryCount: Int {
        let historyHeight = availableHeight.map { $0 - (section == .combined ? 108 : 0) }
        return Self.visibleHistoryCount(recordCount: manager.history.count,
            displayLimit: historyDisplayLimit, availableHeight: historyHeight)
    }

    private var feedbackMessages: [String] {
        [manager.storageError, section.includesCurrentTask ? manager.activityMessage : nil, resourceError]
            .compactMap { $0 }
    }

    private var isInteracting: Bool {
        titleFocused || !taskTitle.isEmpty || isHistoryPresented || isFilesPresented || isFeedbackPresented || linkSessionID != nil || isInboxPresented
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !hasHeightBudget, let error = manager.storageError {
                feedback(error)
                Button(L10n.flowRetry) { manager.retryLoadingStorage() }
                    .buttonStyle(.bordered)
            }
            taskAndHistory
            if !hasHeightBudget, section.includesCurrentTask, let message = manager.activityMessage {
                feedback(message)
            }
            if !hasHeightBudget, let error = resourceError, !isHistoryPresented, !isFilesPresented {
                feedback(error)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(IslandStyle.primaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: isInteracting) { _, interacting in
            onInteractionChanged(interacting)
        }
        .onDisappear { onInteractionChanged(false) }
        .popover(isPresented: Self.guardedPresentationBinding(
            $isHistoryPresented, isEditing: { isEditingResourceNote || isEditingResourceLink }
        ), arrowEdge: .bottom) {
            if let resources {
                coordinatedHistoryBrowser(resources)
            } else {
                historyBrowser
            }
        }
        .popover(isPresented: Self.guardedPresentationBinding(
            $isFilesPresented, isEditing: { isEditingResourceNote || isEditingResourceLink }
        ), arrowEdge: .bottom) {
            if let selectedResourceID, let resources {
                FocusSessionResourcesView(sessionID: selectedResourceID, resources: resources,
                    showsNoteEditor: $isEditingResourceNote, showsLinkEditor: $isEditingResourceLink,
                    pendingTasks: pendingTasks)
            } else if let selectedResourceID, let session = manager.session(id: selectedResourceID) {
                resourceBrowser(for: session)
            }
        }
        .popover(isPresented: $isInboxPresented, arrowEdge: .bottom) {
            if let pendingTasks {
                TaskInboxView(coordinator: pendingTasks, onClose: { isInboxPresented = false })
            }
        }
        .onChange(of: isEditingResourceNote || isEditingResourceLink) { _, editing in
            onLinksPresentationChanged(editing || linkSessionID != nil)
        }
        .popover(isPresented: Self.guardedPresentationBinding(
            Binding(get: { linkSessionID != nil }, set: { presented in
                if !presented {
                    linkSessionID = nil
                    onLinksPresentationChanged(false)
                }
            }), isEditing: { isEditingLink }
        )) {
            if let linkSessionID {
                TaskLinksView(manager: manager, sessionID: linkSessionID, isEditing: $isEditingLink)
            }
        }
        .onDisappear { onLinksPresentationChanged(false) }
    }

    /// 编辑未结束时不允许外部收起链接面板，避免丢失正在编辑的内容。
    static func guardedPresentationBinding(
        _ presented: Binding<Bool>,
        isEditing: @escaping () -> Bool
    ) -> Binding<Bool> {
        Binding(get: { presented.wrappedValue }, set: { value in
            if value || !isEditing() { presented.wrappedValue = value }
        })
    }

    private func showResources(for sessionID: UUID) {
        guard !isEditingResourceNote, !isEditingResourceLink else { return }
        resources?.clearError()
        resourceError = nil
        selectedResourceID = sessionID
        isFilesPresented = true
    }

    private func showLinks(for sessionID: UUID) {
        guard !isEditingLink else { return }
        linkSessionID = sessionID
        onLinksPresentationChanged(true)
    }

    @ViewBuilder
    private var taskAndHistory: some View {
        VStack(alignment: .leading, spacing: 8) {
            if section.includesCurrentTask {
                taskContent
                    .expandedPanelDebugFrame(id: "focusSessionCurrentTask")
            }
            if includesHistory {
                if section.includesCurrentTask { Divider() }
                historyList
                    .expandedPanelDebugFrame(id: "focusSessionRecentTasks")
            }
        }
    }

    @ViewBuilder
    private var taskContent: some View {
        if let session = manager.activeSession {
            if hasHeightBudget {
                compactActiveCard(for: session)
            } else {
                activeCard(for: session)
            }
        } else {
            manualTaskEntry
        }
    }

    private var taskCardLayout: AnyLayout {
        inlineTaskActions ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
    }

    private var manualTaskEntry: some View {
        taskCardLayout {
            if hasHeightBudget {
                HStack {
                    Text(L10n.sectionNookFlow).font(.system(size: 13, weight: .semibold))
                    if !inlineTaskActions { Spacer(minLength: 4) }
                    compactFeedbackButton
                }
                .fixedSize(horizontal: inlineTaskActions, vertical: false)
            }
            HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(IslandStyle.secondaryText)
                .accessibilityHidden(true)
            TextField(L10n.flowTaskPlaceholder, text: $taskTitle)
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .onSubmit(startManualTask)
                .disabled(manager.storageError != nil)
                .frame(maxWidth: .infinity, minHeight: 28)
                .expandedPanelDebugFrame(id: "expandedPanelTaskTitle")
                .expandedPanelDebugFrame(id: "focusSessionTaskInput")
            Button(action: startManualTask) {
                Image(systemName: "play.fill")
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.flowStartTask)
            .accessibilityLabel(L10n.flowStartTask)
            .disabled(manager.storageError != nil)
            .expandedPanelDebugFrame(id: "expandedPanelTaskStart")
            .expandedPanelDebugFrame(id: "focusSessionStartTask")
            inboxButton.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 8)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: IslandTokens.Radius.control))
        .expandedPanelDebugFrame(id: "expandedPanelTaskEntry")
    }

    private func startManualTask() {
        guard manager.start(title: taskTitle) != nil else { return }
        taskTitle = ""
        titleFocused = false
        resourceError = nil
    }

    private func activeCard(for session: FocusSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Label(L10n.flowActive, systemImage: "circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
                Text(session.title)
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(L10n.flowStarted(session.startedAt.formatted(date: .omitted, time: .shortened)))
                    Spacer(minLength: 8)
                    elapsedTime(for: session)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.flowStarted(session.startedAt.formatted(date: .omitted, time: .shortened)))
                    elapsedTime(for: session)
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(IslandStyle.secondaryText)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    noteButton(for: session)
                    webLinkButton(for: session)
                    if resources != nil || !session.linkedFiles.isEmpty {
                        filesButton(for: session)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) {
                    noteButton(for: session)
                    webLinkButton(for: session)
                    if resources != nil || !session.linkedFiles.isEmpty {
                        filesButton(for: session)
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    linkTrayButton
                    inboxButton
                    Spacer(minLength: 8)
                    endSessionButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    linkTrayButton
                    inboxButton
                    endSessionButton
                }
            }
        }
        .controlSize(.small)
        .tint(IslandStyle.primaryText)
    }

    private func filesButton(for session: FocusSession) -> some View {
        Button { showResources(for: session.id) } label: {
            Label(resources == nil ? L10n.flowFileCount(session.linkedFiles.count) : L10n.flowTaskDetails, systemImage: "folder")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
    }

    private func compactActiveCard(for session: FocusSession) -> some View {
        taskCardLayout {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Label(L10n.flowActive, systemImage: "circle.fill")
                        .foregroundStyle(.green)
                        .lineLimit(1)
                    if !inlineTaskActions { Spacer(minLength: 4) }
                    elapsedTime(for: session)
                        .fixedSize()
                        .foregroundStyle(IslandStyle.secondaryText)
                    compactFeedbackButton
                }
                .font(.system(size: 11, weight: .medium))
                Text(session.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit((availableHeight ?? 0) >= 132 ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(session.title)
                    .expandedPanelDebugFrame(id: "focusSessionActiveTitle")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Button { showResources(for: session.id) } label: {
                    if inlineTaskActions {
                        Label(L10n.flowTaskDetails, systemImage: "folder")
                    } else {
                        Image(systemName: "folder")
                    }
                }
                .help(L10n.flowTaskDetails)
                .accessibilityLabel(L10n.flowTaskDetails)
                .expandedPanelDebugFrame(id: "focusSessionTaskDetails")
                Menu {
                    noteButton(for: session)
                    webLinkButton(for: session)
                    linkTrayButton
                    inboxButton
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L10n.flowTaskActions)
                .accessibilityLabel(L10n.flowTaskActions)
                .expandedPanelDebugFrame(id: "focusSessionTaskActions")
                if !inlineTaskActions { Spacer(minLength: 4) }
                endSessionButton
                    .lineLimit(1)
                    .expandedPanelDebugFrame(id: "focusSessionEndTask")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize(horizontal: inlineTaskActions, vertical: false)
        }
    }

    @ViewBuilder
    private var compactFeedbackButton: some View {
        if hasHeightBudget, !feedbackMessages.isEmpty {
            Button { isFeedbackPresented = true } label: {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.plain)
            .help(feedbackMessages.joined(separator: "\n"))
            .accessibilityLabel(feedbackMessages.joined(separator: "\n"))
            .popover(isPresented: $isFeedbackPresented) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(feedbackMessages.enumerated()), id: \.offset) { _, message in
                        feedback(message)
                    }
                    if manager.storageError != nil {
                        Button(L10n.flowRetry) { manager.retryLoadingStorage() }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(12)
                .frame(width: 280)
            }
        }
    }

    private func elapsedTime(for session: FocusSession) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 4) {
                if let end = session.scheduledEndAt {
                    Image(systemName: end <= context.date ? "clock.badge.exclamationmark" : "clock")
                        .foregroundStyle(end <= context.date ? Color.orange : IslandStyle.secondaryText)
                        .help(end <= context.date ? L10n.flowBudgetOverdue
                            : L10n.flowBudgetEnd(end.formatted(date: .omitted, time: .shortened)))
                }
                Text(elapsedString(from: session.startedAt, to: context.date))
                    .monospacedDigit()
            }
        }
    }

    private func webLinkButton(for session: FocusSession) -> some View {
        Button { showLinks(for: session.id) } label: {
            Label(
                session.taskURLs.isEmpty ? L10n.flowWebLinks : L10n.flowWebLinks + " (\(session.taskURLs.count))",
                systemImage: "link"
            )
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.bordered)
        .disabled(manager.storageError != nil)
        .help(L10n.flowWebLinks)
        .accessibilityLabel(L10n.flowWebLinks + " " + session.title)
    }

    private func noteButton(for session: FocusSession) -> some View {
        Button {
            resourceError = nil
            if resources != nil {
                showResources(for: session.id)
            } else if let note = session.linkedNote {
                openNote(note)
            } else {
                if !onCreateLinkedNote() {
                    resourceError = L10n.flowNoteCreationFailed
                }
            }
        } label: {
            Label(session.linkedNote?.title ?? L10n.flowCreateNote, systemImage: "note.text")
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .disabled(manager.storageError != nil && session.linkedNote == nil)
    }

    private var linkTrayButton: some View {
        Button {
            if let resources, let session = manager.activeSession {
                resources.linkTrayFiles(to: session.id)
                resourceError = resources.errorMessage
            } else {
                onLinkTrayFiles()
            }
        } label: {
            Label(trayFileCount == 0 ? L10n.flowEmptyTray : L10n.flowLinkTray, systemImage: "tray")
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.bordered)
        .disabled(trayFileCount == 0 || manager.storageError != nil)
    }

    private var endSessionButton: some View {
        Button(L10n.flowEndTask) {
            resourceError = nil
            isFilesPresented = false
            onEndSession()
        }
        .buttonStyle(.bordered)
        .disabled(manager.storageError != nil)
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: hasHeightBudget ? Self.compactRowSpacing : 2) {
            HStack {
                Text(L10n.flowRecentTasks)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if section == .recentTasks { compactFeedbackButton }
                if !hasHeightBudget {
                    viewAllTasksButton
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(IslandStyle.secondaryText)
                        .fixedSize()
                }
            }
            if manager.history.isEmpty {
                Text(L10n.flowNoRecentTasks)
                    .foregroundStyle(IslandStyle.secondaryText)
                    .lineLimit(2)
            }
            ForEach(manager.history.prefix(visibleHistoryCount)) { record in
                Button {
                    selectedHistoryID = record.id
                    resourceError = nil
                    isHistoryPresented = true
                } label: {
                    historyRow(record, compact: true)
                }
                .buttonStyle(.plain)
                .expandedPanelDebugFrame(id: "expandedPanelHistoryRow-\(record.id.uuidString)")
            }
            if hasHeightBudget {
                HStack {
                    viewAllTasksButton
                    if section == .recentTasks { inboxButton.labelStyle(.iconOnly) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if section == .recentTasks {
                inboxButton
            }
        }
    }

    private var viewAllTasksButton: some View {
        Button(L10n.flowViewAll(manager.history.count)) {
            selectedHistoryID = nil
            resourceError = nil
            isHistoryPresented = true
        }
        .disabled(manager.history.isEmpty)
        .expandedPanelDebugFrame(id: "focusSessionViewAllTasks")
    }

    private func historyRow(_ record: FocusSession, compact: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(record.title)
                .lineLimit(hasHeightBudget && compact ? 1 : nil)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(IslandStyle.secondaryText)
        }
        .frame(maxWidth: .infinity, minHeight: compact ? Self.compactRowHeight : 28, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var inboxButton: some View {
        if pendingTasks != nil {
            Button { isInboxPresented = true } label: {
                Label(L10n.inboxTitle, systemImage: "tray")
            }
            .help(L10n.inboxTitle)
            .accessibilityLabel(L10n.inboxTitle)
            .expandedPanelDebugFrame(id: "focusSessionInbox")
        }
    }

    @ViewBuilder
    private func coordinatedHistoryBrowser(_ resources: FocusResourceCoordinator) -> some View {
        if let selectedHistoryID {
            VStack(alignment: .leading, spacing: 0) {
                Button(L10n.flowBackToHistory) { self.selectedHistoryID = nil }
                    .disabled(isEditingResourceNote || isEditingResourceLink)
                    .padding([.horizontal, .top], 18)
                FocusSessionResourcesView(sessionID: selectedHistoryID, resources: resources,
                    showsNoteEditor: $isEditingResourceNote, showsLinkEditor: $isEditingResourceLink,
                    pendingTasks: pendingTasks)
            }
        } else {
            FocusSessionHistoryView(resources: resources, showsNoteEditor: $isEditingResourceNote,
                showsLinkEditor: $isEditingResourceLink, pendingTasks: pendingTasks)
        }
    }

    private var historyBrowser: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if selectedHistoryID != nil {
                    Button {
                        selectedHistoryID = nil
                        resourceError = nil
                    } label: {
                        Label(L10n.back, systemImage: "chevron.left")
                    }
                }
                Text(L10n.flowAllTasks).font(.headline)
                Spacer()
                Button(L10n.flowClose) { isHistoryPresented = false }
            }
            ScrollView {
                if let record = manager.history.first(where: { $0.id == selectedHistoryID }) {
                    sessionDetails(record)
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(manager.history) { record in
                            Button {
                                selectedHistoryID = record.id
                                resourceError = nil
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    historyRow(record)
                                    if let endedAt = record.endedAt {
                                        Text(endedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(width: 340, height: 400)
    }

    private func resourceBrowser(for session: FocusSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.flowTaskDetails).font(.headline)
                Spacer()
                Button(L10n.flowClose) { isFilesPresented = false }
            }
            ScrollView { sessionDetails(session) }
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(width: 340, height: 360)
    }

    private func sessionDetails(_ session: FocusSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(session.title).font(.headline).textSelection(.enabled)
            Text(L10n.flowStarted(session.startedAt.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption).foregroundStyle(.secondary)
            if let endedAt = session.endedAt {
                Text(L10n.flowEnded(endedAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let note = session.linkedNote {
                Text(L10n.flowLinkedNote).font(.subheadline).foregroundStyle(.secondary)
                Button { openNote(note) } label: {
                    Label(note.title, systemImage: "note.text")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
            if !session.linkedFiles.isEmpty {
                Text(L10n.flowLinkedFiles).font(.subheadline).foregroundStyle(.secondary)
                ForEach(session.linkedFiles, id: \.id) { file in
                    Button { openFile(file) } label: {
                        Label(file.name, systemImage: file.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if session.linkedNote == nil, session.linkedFiles.isEmpty {
                Text(L10n.flowNoResources).foregroundStyle(.secondary)
            }
            webLinkButton(for: session)
            if let error = resourceError {
                feedback(error)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openNote(_ note: LinkedNote) {
        if onOpenNote?(note.id) == true {
            resourceError = nil
            isHistoryPresented = false
            isFilesPresented = false
        } else {
            resourceError = L10n.flowNoteUnavailable
        }
    }

    private func openFile(_ file: LinkedFile) {
        resourceError = onOpenFile?(file) == true ? nil : L10n.flowFileUnavailable
    }

    private func feedback(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.system(size: 12))
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func elapsedString(from start: Date, to now: Date) -> String {
        let total = Int(max(0, now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
