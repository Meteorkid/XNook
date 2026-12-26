import SwiftUI
import EventKit
import AppKit
import Combine

/// 纯内容面板，窗口与悬停逻辑由 NotchContentView 管理。
struct ExpandedPanelView: View {
    typealias Widget = NotchContentView.WidgetType

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.mediaAmbientAnimationEnabled) private var ambientAnimationEnabled
    @Binding var selectedWidget: Widget?
    /// 媒体卡片形变状态，由外壳 `NotchContentView` 持有（换页前要先写源矩形）。
    @ObservedObject var cardMorph: PanelCardMorphStore
    @Binding var calendarRecenterTrigger: Int
    let enabledWidgets: [Widget]
    let panelWidth: CGFloat
    /// 换页期间面板背景的显示宽度。内容根容器和顶部必须和背景同宽同中心，
    /// 不能只放宽外层 proposal 而让内部按固有宽度顶在最左边。
    let panelDisplayWidth: CGFloat
    let mediaManager: MediaManager
    let calendarManager: CalendarManager
    let notesManager: NotesManager
    let trayManager: TrayManager
    let focusSessionManager: FocusSessionManager
    let showHistory: Bool
    let historyDisplayLimit: Int
    let onCreateLinkedNote: () -> Bool
    let onLinkTrayFiles: () -> Void
    let onEndSession: () -> Void
    let onOpenNote: (UUID) -> Bool
    let onOpenFile: (LinkedFile) -> Bool
    let onStartFocus: (EKEvent) -> Void
    let onInteractionChanged: (Bool) -> Void
    /// 网页链接面板展开期间需要暂停自动收起，必须由窗口层知晓。
    let onLinksPresentationChanged: (Bool) -> Void
    let onSettings: () -> Void
    let onClose: () -> Void
    let onMeasurement: (ExpandedPanelMeasurement) -> Void
    /// 面板顶部被物理刘海遮挡的死区，由窗口层按当前屏幕推导
    var deadZone: NotchDeadZone = .none
    var layoutStore: PanelLayoutStore? = nil
    var editRequest: Int = 0
    var onEditRequestHandled: () -> Void = {}
    var focusResources: FocusResourceCoordinator? = nil
    var pendingTasks: PendingTaskCoordinator? = nil
    var activityCoordinator: PanelActivityCoordinator? = nil
    var onEditingChanged: (Bool) -> Void = { _ in }
    var overviewWidth: CGFloat? = nil
    var mediaWidth: CGFloat? = nil
    var visiblePanelHeight: CGFloat? = nil
    var transitionAvailableHeight: CGFloat? = nil
    var transitionManualHeight: CGFloat? = nil
    var onMediaWindowSizeChanged: () -> Void = {}
    var onQuickCapture: (() -> Void)? = nil
    var plugins: PanelPluginStore? = nil
    var refreshPlugins = false
    var onOpenPlugins: (PanelPluginWorkID) -> Void = { _ in }
    var allowsTrayPin = true
    @State private var showsFallbackInbox = false
    @State private var layoutEditor = PanelLayoutEditingSession()
    @State private var layoutSelection: PanelModuleID = .media
    @State private var interactingModules: Set<PanelModuleID> = []
    @State private var linkingModules: Set<PanelModuleID> = []
    @State private var confirmsLayoutRecovery = false
    @State private var layoutRecoveryError: String?
    @State private var layoutEntryError: String?
    @State private var editorToolbarHeight: CGFloat = 0
    @State private var showsLayoutLibrary = false
    @State private var layoutProfiles: PanelLayoutProfileStore?
    @State private var pageMeasurements: [Bool: ExpandedPanelMeasurement] = [:]
    @State private var artworkFrames: [Bool: CGRect] = [:]
    /// 媒体卡片两端共用的坐标系：面板内容区左上角。
    ///
    /// 不能用 `.global`：它是**窗口内坐标**，而窗口换页时会居中缩放（800 ⇄ 460），
    /// 同一个点在两种宽度下量到的 `minX` 差 170pt，直接当动画起点会让卡片横跳。
    /// 内容区坐标系跟着内容走，窗口怎么缩放都不影响两端的相对位置。
    static let cardSpace = "panelMediaCardSpace"

    private var dashboardConfiguration: PanelLayoutConfiguration {
        layoutEditor.isEditing ? layoutEditor.draft : layoutStore?.configuration
            ?? .legacy(enabledWidgetIDs: Set(enabledWidgets.map(\.rawValue)), showHistory: showHistory)
    }
    private func usesDefaultContentFit(isOverview: Bool) -> Bool {
        layoutStore?.shouldFitDefaultContent(automaticallyFit: PanelHeightMode.fitsDefaultContent(
            storedValue: panelHeightMode, legacyAutomaticallyFit: panelAutoSize),
            isEditing: layoutEditor.isEditing, isOverview: isOverview) == true
    }
    private func layoutSignature(for widget: Widget?) -> String {
        layoutStore == nil ? "" : PanelGridGeometry.measurementSignature(
            for: dashboardConfiguration, fitsContent: usesDefaultContentFit(isOverview: widget == nil))
            + (widget == nil && !layoutEditor.isEditing ? plugins?.library.overviewSignature ?? "" : "")
    }

    @AppStorage("panelAutoSize") private var panelAutoSize = SettingsDefaults.bool(for: "panelAutoSize")
    @AppStorage("panelHeightMode") private var panelHeightMode = SettingsDefaults.string(for: "panelHeightMode")
    @AppStorage("showTaskInboxShortcut") private var showTaskInboxShortcut = SettingsDefaults.bool(for: "showTaskInboxShortcut", fallback: true)
    @AppStorage("reduceMotion") private var reduceMotion = SettingsDefaults.bool(for: "reduceMotion")
    @AppStorage("islandBackgroundStyle") private var backgroundStyle = SettingsDefaults.string(for: "islandBackgroundStyle")

    private var shouldReduceMotion: Bool { reduceMotion || systemReduceMotion }
    private var mediaTransition: MediaPageTransition? { cardMorph.transition }
    private var transitionDestination: Widget? { mediaTransition?.toDetail == true ? .media : nil }
    private var artworkInFlight: Bool { mediaTransition?.artwork != nil }
    private var transitioning: Bool { mediaTransition != nil }

    private var usesCompactDetailHeader: Bool { selectedWidget != nil && panelWidth < 240 }
    private var showsLayoutEditorButton: Bool {
        layoutStore != nil && !layoutEditor.isEditing && !usesCompactDetailHeader
    }
    private func headerTopInset(at width: CGFloat, selection: Widget?) -> CGFloat {
        ExpandedPanelLayout.headerTopInset(
            width: width,
            deadZoneWidth: deadZone.width,
            deadZoneHeight: deadZone.height,
            toolbarWidth: max(showsLayoutEditorButton ? 94 : 60,
                selection == nil ? 0 : width < 240 ? 68 : 100)
        )
    }

    private var headerTopInset: CGFloat {
        guard let transition = mediaTransition else {
            return headerTopInset(at: panelWidth, selection: selectedWidget)
        }
        let from = headerTopInset(at: transition.sourceSize.width, selection: selectedWidget)
        let to = headerTopInset(at: transition.targetWidth, selection: transitionDestination)
        return from + (to - from) * transition.progress
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("expandedPanelHeader")
                .expandedPanelDebugFrame(id: "expandedPanelHeader")
            Divider()
                .frame(height: 1)
            if layoutEditor.isEditing {
                PanelLayoutEditorToolbar(editor: layoutEditor, selection: $layoutSelection,
                    onSave: { if let layoutStore { _ = layoutEditor.save(to: layoutStore) } },
                    onCancel: layoutEditor.cancel, availableWidth: panelWidth,
                    onShowLibrary: {
                        if let layoutStore {
                            layoutProfiles = PanelLayoutProfileStore(defaults: layoutStore.defaults)
                            showsLayoutLibrary = true
                        }
                    })
                    .clipShape(RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
                    .padding(.horizontal, ExpandedPanelLayout.outerPadding)
                    .padding(.top, ExpandedPanelLayout.outerPadding)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: PanelEditorToolbarHeightKey.self, value: geometry.size.height)
                        }
                    }
            }
            ZStack(alignment: .top) {
                if selectedWidget == nil || mediaTransition?.toDetail == false {
                    page(.none, width: stagedWidth(for: nil))
                }
                if selectedWidget == .media || mediaTransition?.toDetail == true {
                    page(.media, width: stagedWidth(for: .media))
                }
                if let selectedWidget, selectedWidget != .media {
                    page(selectedWidget, width: panelWidth)
                }
            }
            .frame(width: panelDisplayWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .topLeading) {
                if let transition = mediaTransition, let artwork = transition.artwork {
                    MediaArtworkHeroView(mediaManager: mediaManager,
                        frame: artwork.frame(progress: transition.progress, panelWidth: panelDisplayWidth))
                }
            }
            .clipped()
        }
        .frame(width: panelDisplayWidth, alignment: .top)
        .onReceive(cardMorph.selectionRequests) { select($0) }
        .task(id: mediaTransition?.id) {
            if let id = mediaTransition?.id { await runMediaTransition(id: id) }
        }
        .onChange(of: selectedWidget) { _, selection in
            if let transition = mediaTransition, selection != (transition.toDetail ? nil : .media) {
                cancelMediaTransition()
            }
        }
        .onChange(of: overviewWidth) { _, _ in cancelMediaTransition() }
        .onChange(of: mediaWidth) { _, _ in cancelMediaTransition() }
        .onChange(of: shouldReduceMotion) { _, reduced in
            if reduced, mediaTransition != nil { finishMediaTransition() }
        }
        .expandedPanelDebugCoordinateSpace()
        .onPreferenceChange(PanelEditorToolbarHeightKey.self) { height in
            guard height.isFinite, height >= 0, abs(editorToolbarHeight - height) > 0.5 else { return }
            editorToolbarHeight = height
        }
        .onAppear {
            handleEditRequest()
        }
        .onChange(of: editRequest) { _, _ in handleEditRequest() }
        .onChange(of: layoutEditor.isEditing) { _, editing in
            onEditingChanged(editing)
            reportInteractions()
        }
        .onChange(of: confirmsLayoutRecovery) { _, _ in reportInteractions() }
        .onChange(of: showsFallbackInbox) { _, _ in reportInteractions() }
        .onChange(of: showTaskInboxShortcut) { _, enabled in
            if !enabled { showsFallbackInbox = false }
        }
        .onChange(of: showsLayoutLibrary) { _, _ in reportInteractions() }
        .onChange(of: dashboardConfiguration.signature) { _, _ in
            reportInteractions()
            onLinksPresentationChanged(!linkingModules.intersection(visibleModuleIDs).isEmpty)
        }
        .onDisappear {
            cancelMediaTransition()
            onEditingChanged(false)
            onInteractionChanged(false)
            onLinksPresentationChanged(false)
        }
        .popover(isPresented: $showsLayoutLibrary) {
            if let layoutProfiles {
                PanelLayoutLibraryView(store: layoutProfiles, currentLayout: layoutEditor.draft,
                    isEditing: true, hasUnsavedChanges: layoutEditor.hasChanges, plugins: plugins,
                    onApply: { configuration in
                        try configuration.validate()
                        layoutEditor.draft = configuration
                        layoutSelection = configuration.visibleItems.first?.id ?? .media
                        showsLayoutLibrary = false
                    }, onClose: { showsLayoutLibrary = false })
            }
        }
        .alert(L10n.localized(zh: "恢复默认布局？", en: "Restore Default Layout?"), isPresented: $confirmsLayoutRecovery) {
            Button(L10n.localized(zh: "取消", en: "Cancel"), role: .cancel) {}
            Button(L10n.localized(zh: "恢复默认", en: "Restore")) {
                do { try layoutStore?.reset(); layoutRecoveryError = nil }
                catch { layoutRecoveryError = error.localizedDescription }
            }
        } message: {
            Text(L10n.localized(zh: "只重置组件排列，原布局会留作备份；笔记、文件和任务不受影响。", en: "Only the layout is reset and backed up. Notes, files and tasks are retained."))
        }
        .onExitCommand {
            if transitioning { cancelMediaTransition() }
            else if showsLayoutLibrary { showsLayoutLibrary = false }
            else if layoutEditor.isEditing { layoutEditor.cancel() }
            else if selectedWidget != nil { select(nil) }
            else { onClose() }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: headerTopInset)
                .allowsHitTesting(false)
            GeometryReader { geometry in
                let splitsAtNotch = deadZone.isPresent && headerTopInset == 0
                let sideWidth = splitsAtNotch
                    ? max(0, (geometry.size.width - ExpandedPanelLayout.outerPadding * 2 - deadZone.width) / 2)
                    : nil
                HStack(spacing: 0) {
                    navigation.frame(width: sideWidth, alignment: .leading)
                    if splitsAtNotch {
                        NotchDeadZoneSpacer(zone: deadZone)
                    } else {
                        Spacer(minLength: 0).frame(width: IslandTokens.Spacing.compact)
                    }
                    toolbarActions.frame(width: sideWidth, alignment: .trailing)
                }
                .padding(.horizontal, ExpandedPanelLayout.outerPadding)
                .frame(height: IslandTokens.Layout.headerHeight)
            }
            .frame(height: IslandTokens.Layout.headerHeight)
        }
        .frame(width: headerDisplayWidth)
        .frame(height: IslandTokens.Layout.headerHeight + headerTopInset)
    }

    private var toolbarActions: some View {
        HStack(spacing: IslandTokens.Spacing.compact) {
            // 优先保留导航、编辑、设置和关闭；小屏仍可右键唤出快速记录。
            if let onQuickCapture, selectedWidget == nil, !layoutEditor.isEditing,
               headerDisplayWidth >= max(320, deadZone.width + 280) {
                headerButton(icon: "plus", help: L10n.quickCapture, action: onQuickCapture)
                    .accessibilityIdentifier("panelQuickCapture")
                    .expandedPanelDebugFrame(id: "panelQuickCapture")
                    .disabled(transitioning)
            }
            if showsLayoutEditorButton {
                headerButton(icon: "rectangle.3.group", help: L10n.localized(zh: "编辑布局", en: "Edit Layout"), action: beginLayoutEditing)
                    .accessibilityIdentifier("panelLayoutBegin")
                    .expandedPanelDebugFrame(id: "panelLayoutBegin")
                    .disabled(layoutStore?.canEdit != true)
            }
            headerButton(icon: "gearshape", help: L10n.preferences, action: onSettings)
                .expandedPanelDebugFrame(id: "expandedPanelSettings")
            headerButton(icon: "xmark", help: layoutEditor.hasChanges
                ? L10n.localized(zh: "放弃布局更改并收起面板", en: "Discard layout changes and close panel")
                : L10n.panelClose, action: { layoutEditor.cancel(); onClose() })
                .expandedPanelDebugFrame(id: "expandedPanelClose")
        }
        .fixedSize()
    }

    private func headerButton(icon: String, help: String, action: @escaping () -> Void) -> some View {
        PanelHeaderButton(icon: icon, title: help, reduceMotion: shouldReduceMotion, action: action)
    }

    /// 顶部宽度直接取面板显示宽度，左右两边与背景边缘同步收缩。
    private var headerDisplayWidth: CGFloat { panelDisplayWidth }

    private let navigationControlWidth: CGFloat = 28

    private var navigation: some View {
        GeometryReader { geometry in
            let minimumRowWidth = navigationControlWidth * 2 + IslandTokens.Spacing.tight
            let hasWidgets = !navigationWidgets.isEmpty
            let hasRoomForMenu = geometry.size.width >= minimumRowWidth
            if hasWidgets && !hasRoomForMenu && selectedWidget == nil {
                navigationMenu()
            } else {
                HStack(spacing: 0) {
                    // 返回入口有自己的按钮身份，次要导航换排时不重建标题。
                    overviewNavigationButton.layoutPriority(1)
                    if hasWidgets && hasRoomForMenu {
                        ViewThatFits(in: .horizontal) {
                            navigationButtons(showsTitles: true)
                                .padding(.leading, IslandTokens.Spacing.tight)
                                .fixedSize(horizontal: true, vertical: false)
                            // 媒体转场开始收窄时就使用页名，避免在最终落位时才补上文字。
                            if let currentWidget = mediaTransition == nil ? selectedWidget : .media {
                                navigationMenu(currentWidget: currentWidget)
                                    .padding(.leading, IslandTokens.Spacing.tight)
                                // 刘海侧空间有限时保留可点击的页名，返回按钮的文字位置不变。
                                navigationMenu(currentWidget: currentWidget)
                                    .controlSize(.small)
                                    .padding(.leading, IslandTokens.Spacing.inline / 2)
                            }
                            navigationButtons(showsTitles: false)
                                .padding(.leading, IslandTokens.Spacing.tight)
                                .fixedSize(horizontal: true, vertical: false)
                            navigationMenu().padding(.leading, IslandTokens.Spacing.tight)
                            Color.clear.frame(width: 0, height: navigationControlWidth)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .frame(height: navigationControlWidth)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expandedPanelNavigation")
        .disabled(layoutEditor.isEditing)
        .allowsHitTesting(!transitioning)
        .expandedPanelDebugFrame(id: "expandedPanelNavigation")
    }

    private func navigationButtons(showsTitles: Bool) -> some View {
        HStack(spacing: IslandTokens.Spacing.tight) {
            ForEach(navigationWidgets, id: \.self) { widget in
                navigationButton(title: widget.localizedName, icon: widget.icon, widget: widget, showsTitle: showsTitles)
            }
        }
    }

    private var overviewNavigationButton: some View {
        navigationButton(title: L10n.panelOverview, icon: selectedWidget == nil ? "square.grid.2x2" : "chevron.left",
            widget: nil, showsTitle: true)
            .expandedPanelDebugFrame(id: "expandedPanelOverview")
    }

    private func navigationMenu(currentWidget: Widget? = nil) -> some View {
        Menu {
            Picker(L10n.panelNavigation, selection: selectionBinding) {
                Label(L10n.panelOverview, systemImage: "square.grid.2x2").tag(nil as Widget?)
                ForEach(navigationWidgets, id: \.self) { widget in
                    Label(widget.localizedName, systemImage: widget.icon).tag(Optional(widget))
                }
            }
        } label: {
            Group {
                if let currentWidget {
                    Text(currentWidget.localizedName).lineLimit(1)
                } else {
                    HStack(spacing: IslandTokens.Spacing.inline) {
                        Image(systemName: selectedWidget?.icon ?? "square.grid.2x2")
                        Image(systemName: "chevron.down")
                            .font(.system(size: IslandTokens.Font.micro, weight: .semibold))
                    }
                }
            }
            .font(.system(size: IslandTokens.Font.body, weight: .medium))
            .frame(width: currentWidget == nil ? navigationControlWidth : nil, height: navigationControlWidth)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.panelNavigation)
        .accessibilityLabel(L10n.panelNavigation)
        .accessibilityValue((currentWidget ?? selectedWidget)?.localizedName ?? L10n.panelOverview)
        .expandedPanelDebugFrame(id: currentWidget.map { "expandedPanelNamedNavigation-\($0.rawValue)" }
            ?? "expandedPanelNavigationMenu")
    }

    /// 隐藏的工具仍可从任务记录打开；进入详情后临时保留其导航入口。
    private var navigationWidgets: [Widget] {
        guard let selectedWidget, !enabledWidgets.contains(selectedWidget) else { return enabledWidgets }
        return enabledWidgets + [selectedWidget]
    }

    private func navigationButton(title: String, icon: String, widget: Widget?, showsTitle: Bool) -> some View {
        let isSelected = selectedWidget == widget
        let selectionOpacity: Double
        if let transition = mediaTransition {
            if isSelected { selectionOpacity = 1 - Double(transition.progress) }
            else { selectionOpacity = widget == transitionDestination ? Double(transition.progress) : 0 }
        } else {
            selectionOpacity = isSelected ? 1 : 0
        }
        return Button { select(widget) } label: {
            Group {
                if widget == nil {
                    ViewThatFits(in: .horizontal) {
                        navigationLabel(title: title, icon: icon, showsTitle: true, isOverview: true)
                        navigationLabel(title: title, icon: icon, showsTitle: false, isOverview: true)
                    }
                } else {
                    navigationLabel(title: title, icon: icon, showsTitle: showsTitle, isOverview: false)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: IslandTokens.Radius.control)
                    .fill(IslandStyle.insetFill(for: colorScheme))
                    .opacity(selectionOpacity)
            }
            .clipShape(RoundedRectangle(cornerRadius: IslandTokens.Radius.control))
        }
        .buttonStyle(.plain)
        .help(widget == nil && selectedWidget != nil ? L10n.panelBack : title)
        .accessibilityLabel(widget == nil && selectedWidget != nil ? L10n.panelBack : title)
        .accessibilityIdentifier(widget == nil ? "expandedPanelOverview" : "expandedPanelNav-\(widget!.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func navigationLabel(title: String, icon: String, showsTitle: Bool, isOverview: Bool) -> some View {
        let overviewPadding: CGFloat = panelDisplayWidth < 240 ? 1 : 4
        let titlePadding = isOverview ? overviewPadding : 8
        return HStack(spacing: IslandTokens.Spacing.inline) {
            Image(systemName: icon)
                .frame(width: isOverview ? 14 : nil)
            if showsTitle {
                Text(title).lineLimit(1)
                    .expandedPanelDebugFrame(id: isOverview ? "expandedPanelOverviewTitle" : "expandedPanelNavTitle-\(icon)")
            }
        }
        .font(.system(size: IslandTokens.Font.body, weight: .medium))
        .padding(.horizontal, showsTitle ? titlePadding : 0)
        .frame(minWidth: navigationControlWidth, minHeight: navigationControlWidth)
        .fixedSize()
    }

    private var focusContent: some View {
        FocusSessionView(
            manager: focusSessionManager,
            historyDisplayLimit: historyDisplayLimit,
            trayFileCount: trayManager.files.count,
            onCreateLinkedNote: onCreateLinkedNote,
            onLinkTrayFiles: onLinkTrayFiles,
            onEndSession: onEndSession,
            showHistory: showHistory,
            onOpenNote: onOpenNote,
            onOpenFile: onOpenFile,
            onInteractionChanged: { reportModuleInteraction(.currentTask, active: $0) },
            onLinksPresentationChanged: { reportModuleLinks(.currentTask, active: $0) },
            resources: focusResources, pendingTasks: pendingTasks
        )
        .padding(ExpandedPanelLayout.cardPadding)
        .background(moduleFill, in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expandedPanelRecentTasks")
        .expandedPanelDebugFrame(id: "expandedPanelRecentTasks")
    }

    /// 概览页：配置了布局时走仪表盘网格，否则退回旧的等分概览 + 任务卡。
    ///
    /// 这两种分支都可能返回多个兄弟视图。`overviewPage` 外面是
    /// `ZStack(alignment: .topLeading)`，把 TupleView 直接交给 ZStack 会让
    /// 错误提示、组件网格、待办入口全部叠在同一坐标（实测待办入口与笔记卡片
    /// 同为 y=49）。这里统一收进一个纵向容器，显式规定先网格后任务。
    @ViewBuilder
    private func overviewPage(width pageWidth: CGFloat) -> some View {
        if let layoutStore {
            VStack(alignment: .leading, spacing: ExpandedPanelLayout.columnSpacing) {
                if let layoutEntryError {
                    Text(layoutEntryError).font(.caption).foregroundStyle(.secondary)
                }
                if !layoutEditor.isEditing, let issue = layoutRecoveryError ?? layoutStore.loadError {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(issue).font(.caption).foregroundStyle(.secondary)
                        Button(L10n.localized(zh: "恢复默认布局…", en: "Restore Default Layout…")) { confirmsLayoutRecovery = true }
                    }
                }
                let items = layoutEditor.isEditing ? [] : plugins?.library.overview ?? []
                if !items.isEmpty {
                    PanelPluginStrip(items: items, width: max(1, pageWidth - 2 * ExpandedPanelLayout.outerPadding),
                                     active: refreshPlugins && selectedWidget == nil && !transitioning, open: onOpenPlugins)
                }
                if items.isEmpty || !visibleModuleIDs.isEmpty {
                    PanelDashboardGrid(
                        configuration: Binding(get: { dashboardConfiguration }, set: { if layoutEditor.isEditing { layoutEditor.draft = $0 } }),
                        selection: $layoutSelection, width: max(1, pageWidth - ExpandedPanelLayout.outerPadding * 2),
                        isEditing: layoutEditor.isEditing, summary: moduleSummary, moduleFill: moduleFill,
                        fitsContent: usesDefaultContentFit(isOverview: true)
                    ) { item, size in moduleView(item.id, size: size) }
                }
                if showTaskInboxShortcut, let pendingTasks, !layoutEditor.isEditing,
                   !visibleModuleIDs.contains(.currentTask), !visibleModuleIDs.contains(.recentTasks) {
                    Button { showsFallbackInbox = true } label: {
                        Label("\(L10n.inboxShortTitle) \(pendingTasks.visibleTasks.count)", systemImage: "tray")
                    }
                    .accessibilityLabel(L10n.inboxTitle)
                    .accessibilityIdentifier("panelTaskInboxFallback")
                    .expandedPanelDebugFrame(id: "panelTaskInboxFallback")
                    .popover(isPresented: $showsFallbackInbox) {
                        TaskInboxView(coordinator: pendingTasks, onClose: { showsFallbackInbox = false })
                    }
                }
            }
            .frame(width: max(0, pageWidth - ExpandedPanelLayout.outerPadding * 2), alignment: .topLeading)
        } else {
            VStack(alignment: .leading, spacing: ExpandedPanelLayout.columnSpacing) {
                if enabledWidgets.isEmpty {
                    Text(L10n.panelNoWidgets)
                        .font(.system(size: IslandTokens.Font.body))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, IslandTokens.Spacing.group)
                } else {
                    overview(forWidth: pageWidth)
                }
                focusContent
            }
            .frame(width: max(0, pageWidth - ExpandedPanelLayout.outerPadding * 2), alignment: .topLeading)
        }
    }

    private func detailPage(_ widget: Widget) -> some View {
        widgetView(for: widget, isDetail: true)
            .padding(ExpandedPanelLayout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(moduleFill, in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
    }

    private func stagedWidth(for widget: Widget?) -> CGFloat {
        guard let transition = mediaTransition else { return panelWidth }
        return widget == selectedWidget ? transition.sourceSize.width : transition.targetWidth
    }

    private func page(_ widget: Widget?, width: CGFloat) -> some View {
        let active = widget == selectedWidget
        let isDetail = widget == .media
        let opacity = mediaTransition?.opacity(isSource: active) ?? 1
        let scale = transitioning && width > 0 ? min(1, panelDisplayWidth / width) : 1
        return ScrollView {
            VStack(alignment: .leading, spacing: IslandTokens.Spacing.compact) {
                if let activityCoordinator, let event = activityCoordinator.current {
                    PanelActivitySummaryView(event: event,
                        onDismiss: { activityCoordinator.dismissCurrent(event) },
                        onAction: { activityCoordinator.performCurrentAction(event) })
                        .accessibilityIdentifier("panelActivitySummary")
                }
                if let widget {
                    detailPage(widget)
                        .frame(width: max(0, width - ExpandedPanelLayout.outerPadding * 2), alignment: .topLeading)
                } else {
                    overviewPage(width: width)
                }
            }
            .padding(ExpandedPanelLayout.outerPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: PanelContentHeightKey.self, value: ExpandedPanelMeasurement(
                        width: width,
                        height: geometry.size.height + ExpandedPanelLayout.headerHeight
                            + headerTopInset(at: width, selection: widget)
                            + (layoutEditor.isEditing ? editorToolbarHeight : 0),
                        selectedWidget: widget, enabledWidgets: enabledWidgets,
                        layoutSignature: layoutSignature(for: widget), isEditingLayout: layoutEditor.isEditing
                    ))
                }
            }
        }
        .frame(width: width)
        .coordinateSpace(name: Self.cardSpace)
        .scrollIndicators(.never)
        // 排版一直使用端点宽度。过渡中的宽页从中心收进视口，避免裁去两侧控件。
        .scaleEffect(scale, anchor: .top)
        .opacity(opacity)
        .allowsHitTesting(active && !transitioning)
        .accessibilityHidden(!active)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expandedPanelBody")
        .expandedPanelDebugFrame(id: "expandedPanelBody")
        .environment(\.mediaAmbientAnimationEnabled, ambientAnimationEnabled && active && !transitioning)
        .onPreferenceChange(PanelContentHeightKey.self) { measurement in
            if let measurement {
                if widget == nil || isDetail { pageMeasurements[isDetail] = measurement }
                // 退出中的详情页仍可能上报最后一帧。读取此刻的绑定，不能覆盖新概览的测量。
                if widget == selectedWidget { onMeasurement(measurement) }
            }
        }
        .onPreferenceChange(MediaArtworkFrameKey.self) { frame in
            if widget == nil || isDetail { artworkFrames[isDetail] = frame }
        }
    }

    private func select(_ widget: Widget?) {
        if transitioning {
            if widget == transitionDestination { return }
            cancelMediaTransition()
        }
        guard widget != selectedWidget else { return }
        if widget == nil, notesManager.isEditing, !notesManager.closeEditor() { return }
        let fromMedia = selectedWidget == .media
        let toMedia = widget == .media
        guard !shouldReduceMotion, !layoutEditor.isEditing,
              (selectedWidget == nil && toMedia) || (fromMedia && widget == nil),
              let source = pageMeasurements[fromMedia],
              abs(source.width - panelWidth) < 0.5 else {
            selectedWidget = widget
            return
        }
        pageMeasurements[toMedia] = nil
        artworkFrames[toMedia] = nil
        cardMorph.transition = MediaPageTransition(
            toDetail: toMedia,
            sourceSize: CGSize(width: source.width, height: visiblePanelHeight ?? boundedHeight(source.height)),
            targetWidth: (toMedia ? mediaWidth : overviewWidth) ?? panelWidth
        )
    }

    private var selectionBinding: Binding<Widget?> {
        Binding(get: { selectedWidget }, set: { select($0) })
    }

    private func boundedHeight(_ measured: CGFloat) -> CGFloat {
        let manualHeight = SettingsDefaults.double(for: "panelBaseHeight")
        let maximum = ExpandedPanelLayout.maximumHeight(
            availableHeight: transitionAvailableHeight ?? 900,
            automaticallyFit: PanelHeightMode.resolved(storedValue: panelHeightMode,
                legacyAutomaticallyFit: panelAutoSize) == .automatic,
            manualMaxHeight: transitionManualHeight ?? manualHeight)
        return ExpandedPanelLayout.height(measuredContentHeight: measured, maximumHeight: maximum)
    }

    @MainActor
    private func runMediaTransition(id: UUID) async {
        let waitUntil = ProcessInfo.processInfo.systemUptime + 0.2
        while !Task.isCancelled, let transition = mediaTransition, transition.id == id {
            if let target = pageMeasurements[transition.toDetail],
               abs(target.width - transition.targetWidth) < 0.5 {
                var prepared = transition
                let targetSize = CGSize(width: transition.targetWidth, height: boundedHeight(target.height))
                prepared.targetHeight = targetSize.height
                // 将两页横坐标都换算到面板中心。窗口变宽/变窄时无需重新测量端点。
                if let from = visibleArtwork(for: !transition.toDetail, panelSize: transition.sourceSize),
                   let to = visibleArtwork(for: transition.toDetail, panelSize: targetSize) {
                    prepared.artwork = MediaArtworkTransition(
                        source: from.offsetBy(dx: -transition.sourceSize.width / 2, dy: 0),
                        destination: to.offsetBy(dx: -transition.targetWidth / 2, dy: 0)
                    )
                }
                cardMorph.transition = prepared
                onMediaWindowSizeChanged()
                break
            }
            if ProcessInfo.processInfo.systemUptime >= waitUntil {
                finishMediaTransition()
                return
            }
            try? await Task.sleep(for: .milliseconds(16))
        }

        // 给窗口一轮布局以容纳目标页，再开始第一帧。后续所有视图共享一个单调时钟。
        try? await Task.sleep(for: .milliseconds(16))
        let started = ProcessInfo.processInfo.systemUptime
        while !Task.isCancelled, var transition = mediaTransition, transition.id == id {
            transition.progress = MediaPageTransition.easedProgress(elapsed: cardMorph.elapsedTime(started))
            if transition.progress >= 1 {
                finishMediaTransition()
                return
            }
            cardMorph.transition = transition
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func visibleArtwork(for isDetail: Bool, panelSize: CGSize) -> CGRect? {
        guard let rect = artworkFrames[isDetail], rect.width > 1, rect.height > 1 else { return nil }
        let inset = headerTopInset(at: panelSize.width, selection: isDetail ? .media : nil)
        let bodyHeight = max(0, panelSize.height - ExpandedPanelLayout.headerHeight - inset)
        let viewport = CGRect(x: 0, y: 0, width: panelSize.width, height: bodyHeight)
        return viewport.insetBy(dx: -0.5, dy: -0.5).contains(rect) ? rect : nil
    }

    private func finishMediaTransition() {
        guard let transition = mediaTransition else { return }
        let destination: Widget? = transition.toDetail ? .media : nil
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            selectedWidget = destination
            if let measurement = pageMeasurements[transition.toDetail] { onMeasurement(measurement) }
            cancelMediaTransition()
        }
    }

    private func cancelMediaTransition() {
        guard transitioning else { return }
        cardMorph.transition = nil
        onMediaWindowSizeChanged()
    }

    private func overview(forWidth width: CGFloat) -> some View {
        let count = ExpandedPanelLayout.columnCount(width: width, widgetCount: enabledWidgets.count)
        let mediaColumn = count == enabledWidgets.count ? enabledWidgets.firstIndex(of: .media) : nil
        return PanelWidgetGrid(columns: count, emphasizedColumn: mediaColumn) {
            ForEach(enabledWidgets, id: \.self) { widget in
                widgetView(for: widget, isDetail: false)
                    .padding(ExpandedPanelLayout.cardPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(moduleFill, in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("expandedPanelWidget-\(widget.rawValue)")
                    .expandedPanelDebugFrame(id: "expandedPanelWidget-\(widget.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expandedPanelWidgets")
        .expandedPanelDebugFrame(id: "expandedPanelWidgets")
    }

    private var moduleFill: Color {
        let style = IslandBackgroundStyle.resolved(from: backgroundStyle)
        let glass = IslandBackgroundPolicy.usesGlass(style: style,
            supportsGlass: IslandCapabilities.supportsLiquidGlass && IslandCapabilities.useLiquidGlassBackground,
            isDark: colorScheme == .dark, reduceTransparency: reduceTransparency)
        return glass ? Color.black.opacity(0.18)
            : (colorScheme == .dark ? Color(white: 17.0 / 255.0) : Color(white: 0.92))
    }

    @ViewBuilder
    private func widgetView(for widget: Widget, isDetail: Bool) -> some View {
        switch widget {
        case .media:
            MediaWidgetView(mediaManager: mediaManager, isDetail: isDetail, onShowAll: { select(.media) },
                            reportsArtworkFrame: true, hidesArtwork: artworkInFlight)
        case .calendar:
            CalendarWidgetView(
                calendarManager: calendarManager,
                recenterTrigger: $calendarRecenterTrigger,
                onStartFocus: onStartFocus,
                isDetail: isDetail,
                onShowAll: { select(.calendar) }
            )
        case .notes:
            NotesWidgetView(notesManager: notesManager, isDetail: isDetail, onShowAll: { select(.notes) }, onInteractionChanged: { reportModuleInteraction(.notes, active: $0) })
        case .tray:
            TrayWidgetView(trayManager: trayManager, isDetail: isDetail, onShowAll: { select(.tray) },
                           onFileDrop: focusResources?.handleFileDrop,
                           onInteractionChanged: allowsTrayPin && isDetail
                               ? { reportModuleInteraction(.tray, active: $0) } : nil)
        }
    }
    private func beginLayoutEditing() {
        guard let layoutStore else { return }
        guard linkingModules.isEmpty else {
            layoutEntryError = L10n.localized(zh: "请先完成网页链接编辑，再调整布局。", en: "Finish editing the task links before changing the layout.")
            return
        }
        guard !notesManager.isEditing || notesManager.closeEditor() else { return }
        layoutEntryError = nil
        cancelMediaTransition()
        selectedWidget = nil
        layoutEditor.begin(from: layoutStore)
        if layoutEditor.isEditing {
            if !layoutEditor.draft.visibleItems.contains(where: { $0.id == layoutSelection }) {
                layoutSelection = layoutEditor.draft.visibleItems.first?.id ?? .media
            }
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private func handleEditRequest() {
        guard editRequest > 0 else { return }
        beginLayoutEditing()
        onEditRequestHandled()
    }

    private var visibleModuleIDs: Set<PanelModuleID> { Set(dashboardConfiguration.visibleItems.map(\.id)) }

    private func reportModuleInteraction(_ id: PanelModuleID, active: Bool) {
        if active { interactingModules.insert(id) } else { interactingModules.remove(id) }
        reportInteractions()
    }
    private func reportModuleLinks(_ id: PanelModuleID, active: Bool) {
        if active { linkingModules.insert(id) } else { linkingModules.remove(id) }
        onLinksPresentationChanged(!linkingModules.intersection(visibleModuleIDs).isEmpty)
    }
    private func reportInteractions() {
        onInteractionChanged(layoutEditor.isEditing || confirmsLayoutRecovery || showsFallbackInbox || showsLayoutLibrary
            || (selectedWidget == .tray && interactingModules.contains(.tray))
            || !interactingModules.intersection(visibleModuleIDs).isEmpty)
    }

    private func moduleSummary(_ id: PanelModuleID) -> String {
        switch id {
        case .media: return mediaManager.currentTitle.isEmpty ? L10n.localized(zh: "播放与歌词", en: "Playback and lyrics") : mediaManager.currentTitle
        case .calendar: return calendarManager.displayedDate.formatted(date: .abbreviated, time: .omitted)
        case .notes: return "\(notesManager.notes.count) " + L10n.localized(zh: "条笔记", en: "notes")
        case .tray: return "\(trayManager.files.count) " + L10n.localized(zh: "个文件", en: "files")
        case .currentTask: return focusSessionManager.activeSession?.title ?? L10n.flowTaskPlaceholder
        case .recentTasks: return "\(focusSessionManager.history.count) " + L10n.localized(zh: "条任务记录", en: "tasks")
        }
    }

    @ViewBuilder
    private func moduleView(_ id: PanelModuleID, size: CGSize) -> some View {
        switch id {
        case .media:
            MediaWidgetView(mediaManager: mediaManager, isDetail: false, onShowAll: { select(.media) },
                            availableHeight: size.height, reportsArtworkFrame: true, hidesArtwork: artworkInFlight)
                .environment(\.mediaAmbientAnimationEnabled,
                    ambientAnimationEnabled && visibleModuleIDs.contains(.media) && !layoutEditor.isEditing && !transitioning)
        case .calendar:
            CalendarWidgetView(calendarManager: calendarManager, recenterTrigger: $calendarRecenterTrigger,
                onStartFocus: onStartFocus, isDetail: false, onShowAll: { select(.calendar) }, availableHeight: size.height)
        case .notes:
            NotesWidgetView(notesManager: notesManager, isDetail: false, onShowAll: { select(.notes) },
                onInteractionChanged: { reportModuleInteraction(.notes, active: $0) }, availableHeight: size.height)
        case .tray:
            TrayWidgetView(trayManager: trayManager, isDetail: false, onShowAll: { select(.tray) },
                           availableHeight: size.height, onFileDrop: focusResources?.handleFileDrop)
        case .currentTask, .recentTasks:
            FocusSessionView(manager: focusSessionManager, historyDisplayLimit: historyDisplayLimit,
                trayFileCount: trayManager.files.count, onCreateLinkedNote: onCreateLinkedNote,
                onLinkTrayFiles: onLinkTrayFiles, onEndSession: onEndSession, showHistory: true,
                onOpenNote: onOpenNote, onOpenFile: onOpenFile,
                onInteractionChanged: { reportModuleInteraction(id, active: $0) },
                onLinksPresentationChanged: { reportModuleLinks(id, active: $0) },
                section: id == .currentTask ? .currentTask : .recentTasks, availableHeight: size.height,
                inlineTaskActions: id == .currentTask && size.width >= 480 && usesDefaultContentFit(isOverview: true),
                resources: focusResources, pendingTasks: pendingTasks)
        }
    }

}

struct ExpandedPanelDebugGeometryKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private struct ExpandedPanelDebugGeometryEnabledKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var reportsExpandedPanelDebugGeometry: Bool {
        get { self[ExpandedPanelDebugGeometryEnabledKey.self] }
        set { self[ExpandedPanelDebugGeometryEnabledKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    fileprivate func expandedPanelDebugCoordinateSpace() -> some View {
        #if DEBUG
        coordinateSpace(name: "expandedPanelDebugGeometry")
        #else
        self
        #endif
    }

    @ViewBuilder
    func expandedPanelDebugFrame(id: String) -> some View {
        #if DEBUG
        modifier(ExpandedPanelDebugGeometryModifier(id: id))
        #else
        self
        #endif
    }
}

#if DEBUG
/// 离屏渲染不提供 SwiftUI 虚拟 AX 节点；诊断开启时从真实视图读取几何，发布构建不编译此层。
private struct ExpandedPanelDebugGeometryModifier: ViewModifier {
    let id: String
    @Environment(\.reportsExpandedPanelDebugGeometry) private var enabled

    func body(content: Content) -> some View {
        content.background {
            if enabled {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: ExpandedPanelDebugGeometryKey.self,
                        value: [id: geometry.frame(in: .named("expandedPanelDebugGeometry"))]
                    )
                }
            }
        }
    }
}
#endif

private struct PanelEditorToolbarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct PanelContentHeightKey: PreferenceKey {
    static var defaultValue: ExpandedPanelMeasurement? = nil
    static func reduce(value: inout ExpandedPanelMeasurement?, nextValue: () -> ExpandedPanelMeasurement?) {
        if let next = nextValue(), next.matches(width: next.width, selectedWidget: next.selectedWidget, enabledWidgets: next.enabledWidgets, layoutSignature: next.layoutSignature, isEditingLayout: next.isEditingLayout) {
            value = next
        }
    }
}

/// 同一层级的组件保留视图身份，每行以自然高度最高的卡片为准。
struct PanelWidgetGrid: Layout {
    var columns: Int
    var emphasizedColumn: Int? = nil
    private var spacing: CGFloat { ExpandedPanelLayout.columnSpacing }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = resolvedWidth(proposal.width, subviews: subviews)
        let heights = rowHeights(width: width, subviews: subviews)
        return CGSize(width: width, height: heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = max(1, columns)
        let widths = ExpandedPanelLayout.columnWidths(contentWidth: bounds.width,
            columns: count, emphasizedColumn: emphasizedColumn)
        let heights = rowHeights(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for index in subviews.indices {
            let row = index / count
            let column = index % count
            if column == 0, row > 0 { y += heights[row - 1] + spacing }
            subviews[index].place(
                at: CGPoint(x: bounds.minX + widths.prefix(column).reduce(0, +) + CGFloat(column) * spacing, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: widths[column], height: heights[row])
            )
        }
    }

    private func resolvedWidth(_ proposed: CGFloat?, subviews: Subviews) -> CGFloat {
        if let proposed, proposed.isFinite { return max(0, proposed) }
        let cellWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.filter(\.isFinite).max() ?? 0
        return cellWidth * CGFloat(max(1, columns)) + CGFloat(max(0, columns - 1)) * spacing
    }

    private func rowHeights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let count = max(1, columns)
        let widths = ExpandedPanelLayout.columnWidths(contentWidth: width,
            columns: count, emphasizedColumn: emphasizedColumn)
        var heights: [CGFloat] = []
        for index in subviews.indices {
            let height = subviews[index].sizeThatFits(ProposedViewSize(width: widths[index % count], height: nil)).height
            if index % count == 0 { heights.append(0) }
            heights[index / count] = max(heights[index / count], height.isFinite ? max(0, height) : 0)
        }
        return heights
    }
}

/// 点击与键盘请求共用入口，窗口和内容共用同一帧的尺寸与进度。
@MainActor
final class PanelCardMorphStore: ObservableObject {
    @Published var transition: MediaPageTransition?
    let selectionRequests = PassthroughSubject<NotchContentView.WidgetType?, Never>()
    var elapsedTime: (TimeInterval) -> TimeInterval = { ProcessInfo.processInfo.systemUptime - $0 }
}
