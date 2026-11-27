import SwiftUI
import EventKit
import AppKit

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
    /// 换页开始（英雄层已建立，但还没真正起跳）与真正起跳/结束。
    /// 顶部导航和工具栏等到起跳那一帧再收，不能跟着 selectedWidget 抢跑。
    var mediaPanelArmed: Bool = false
    var onMediaHeroArmed: () -> Void = {}
    var onMediaHeroStarted: () -> Void = {}
    var onMediaHeroEnded: () -> Void = {}
    /// 外壳统一驱动的英雄层进度。
    var heroProgress: CGFloat = 0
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
    @State private var mediaHero: MediaHeroTransition?
    @State private var mediaHeroOverlayOpacity: Double = 1
    @State private var mediaHeroPageOpacity: Double = 1
    @State private var mediaHeroRealCardVisible = false
    @State private var overviewMediaAmbientOpacity: Double = 1
    @State private var mediaHeroStartedAt: Date?
    @State private var overviewRevealSuppressed = false
    @State private var mediaHeroLandingOffset: CGFloat = 0
    @State private var mediaHeroStarted = false
    @State private var mediaHeroIsFinishing = false
    @State private var mediaHeroFinishStartedAt: Date?
    @State private var mediaHeroFinishToken = 0

    private static let mediaHeroFinishTicker = Timer.publish(every: 1.0 / 120.0, on: .main, in: .common).autoconnect()
    @State private var mediaHeroFinishArmed = false
    @State private var mediaHeroToken = 0
    @State private var navSelectionWidget: Widget?
    @State private var navSelectionIsCustom = false
    @Namespace private var navSelectionNamespace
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
    private var usesDefaultContentFit: Bool {
        layoutStore?.shouldFitDefaultContent(automaticallyFit: PanelHeightMode.fitsDefaultContent(
            storedValue: panelHeightMode, legacyAutomaticallyFit: panelAutoSize),
            isEditing: layoutEditor.isEditing, isOverview: selectedWidget == nil) == true
    }
    private var layoutSignature: String {
        layoutStore == nil ? "" : PanelGridGeometry.measurementSignature(
            for: dashboardConfiguration, fitsContent: usesDefaultContentFit)
    }

    @AppStorage("panelAutoSize") private var panelAutoSize = SettingsDefaults.bool(for: "panelAutoSize")
    @AppStorage("panelHeightMode") private var panelHeightMode = SettingsDefaults.string(for: "panelHeightMode")
    @AppStorage("showTaskInboxShortcut") private var showTaskInboxShortcut = SettingsDefaults.bool(for: "showTaskInboxShortcut", fallback: true)
    @AppStorage("reduceMotion") private var reduceMotion = SettingsDefaults.bool(for: "reduceMotion")
    @AppStorage("islandBackgroundStyle") private var backgroundStyle = SettingsDefaults.string(for: "islandBackgroundStyle")

    private var shouldReduceMotion: Bool { reduceMotion || systemReduceMotion }
    /// 换页刚发生时 `mediaHero` 可能还没有进入本轮渲染，但 `cardMorph.morph`
    /// 已经在同一事务里写入；先按 morph 把真实页面藏住，避免目标页闪现。
    private var mediaPageOpacity: Double {
        if mediaHero == nil, cardMorph.morph != nil, !mediaHeroStarted { return 0 }
        return mediaHero == nil ? 1 : mediaHeroPageOpacity
    }

    @ViewBuilder
    private var mediaHeroOverlay: some View {
        if let mediaHero {
            TimedMediaHero(mediaManager: mediaManager,
                           transition: mediaHero,
                           panelWidth: panelWidth,
                           displayedPanelWidth: mediaHero.toDetail
                               ? panelDisplayWidth
                               : (mediaHero.targetPanelWidth ?? panelWidth),
                           fill: moduleFill,
                           start: mediaHeroStartedAt,
                           landingDistance: overviewLandingDistance)
                .opacity(mediaHeroOverlayOpacity)
        } else if let morph = cardMorph.morph, let source = morph.sourceGeometry {
            // 英雄层状态晚到时，先用同一份源几何画在第一帧；
            // 进度为 0 且目标未就绪，不会提前移动。
            MediaCardHeroView(
                mediaManager: mediaManager,
                transition: MediaHeroTransition(
                    source: source,
                    sourcePanelWidth: morph.sourcePanelWidth,
                    target: source,
                    targetReady: false,
                    toDetail: morph.toDetail
                ),
                panelWidth: panelWidth,
                displayedPanelWidth: panelDisplayWidth,
                fill: moduleFill,
                progress: 0
            )
            .modifier(HorizontalShift(shift: mediaHeroLandingOffset))
            .opacity(mediaHeroStarted ? mediaHeroOverlayOpacity : 0)
        }
    }

    /// 反向换页期间真实概览卡完全让位给英雄卡；英雄层结束的那一拍再显示。
    /// 这样落位过程中不会出现两张卡、双份标题或半透明残影。
    private var hidesOverviewMediaCard: Bool {
        guard let mediaHero else { return false }
        // 反向终场：英雄卡快落到左侧槽位时，真实媒体卡先回来并压在它下面，
        // 等英雄层淡出时交叉交接；否则中间会空出一张黑槽（专辑“消失又闪现”）。
        if !mediaHero.toDetail {
            return !mediaHeroRealCardVisible
        }
        return true
    }


    /// 终场交叉淡入时，英雄层和概览页一起向左滑。两者位移量、动画曲线完全相同，
    /// 英雄卡始终严丝合缝地压在真实网格卡上，不会出现两张卡或残影。
    private var overviewLandingDistance: CGFloat {
        guard let width = cardMorph.overviewPanelWidth,
              let geometry = cardMorph.overviewGeometry else { return 0 }
        return max(0, width / 2 - geometry.card.midX)
    }

    private var usesCompactDetailHeader: Bool { selectedWidget != nil && panelWidth < 240 }
    private var showsLayoutEditorButton: Bool {
        layoutStore != nil && !layoutEditor.isEditing && !usesCompactDetailHeader
    }
    private var headerTopInset: CGFloat {
        ExpandedPanelLayout.headerTopInset(
            width: panelWidth,
            deadZoneWidth: deadZone.width,
            deadZoneHeight: deadZone.height,
            toolbarWidth: max(showsLayoutEditorButton ? 94 : 60,
                selectedWidget == nil ? 0 : usesCompactDetailHeader ? 68 : 100)
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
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
            ScrollView {
                VStack(alignment: .leading, spacing: IslandTokens.Spacing.compact) {
                    if let activityCoordinator, let event = activityCoordinator.current {
                        PanelActivitySummaryView(event: event,
                            onDismiss: { activityCoordinator.dismissCurrent(event) },
                            onAction: { activityCoordinator.performCurrentAction(event) })
                            .accessibilityIdentifier("panelActivitySummary")
                    }
                    // 两页叠在同一位置，且**硬切**，不做交叉淡入。
                    //
                    // 1.1.4.2 试过三种写法，只有硬切能保证新页一次铺开：
                    //    a. 作为 VStack 兄弟节点 → 转场期间两页同时占位，高度先涨到两页之和再回落；
                    //    b. 叠放 + 交叉淡入 → 退场中的旧页仍按旧宽度布局，被窄容器裁掉右半截；
                    //    c. 叠放 + 硬切 → 新页在正确的宽度下一次性铺开。
                    // 1.4.4 给媒体卡片加英雄转场时又踩了一次：`matchedGeometryEffect` 在这个
                    // 自定义 Layout（`PanelDashboardLayout` 直接 place 到算好的 frame）里不插值，
                    // 卡片是一帧到位的；而 `.animation(value:)` 还会给页面切换套上默认的
                    // 透明度转场，于是详情页半透明地叠在概览上，出现重影。
                    // 现在改成显式几何：见 `CardMorphIn`，由它把卡片从源矩形缩放到自身矩形。
                    ZStack(alignment: .top) {
                        if selectedWidget == nil {
                            TimedOverviewReveal(start: mediaHeroStartedAt,
                                                landingDistance: overviewLandingDistance,
                                                transitioning: mediaHero != nil || overviewRevealSuppressed) {
                                overviewPage(width: panelWidth)
                            }
                            .opacity(mediaPageOpacity)
                                .allowsHitTesting(mediaHero == nil)
                        } else if let selectedWidget {
                            detailPage(selectedWidget)
                                // 详情页始终按终宽 460 排布。换页期间外层画布会临时放宽，
                                // 若让它跟着画布拉伸，卡片会贴在左边、右侧全是空的，看起来
                                // 就是“上面宽、下面折在左边”。固定宽度后在父容器里居中。
                                .frame(width: max(0, panelWidth - ExpandedPanelLayout.outerPadding * 2),
                                       alignment: .topLeading)
                                // `mediaHero` 的写入即使和 `selectedWidget` 同一次事务，
                                // 真正出现仍可能晚一两帧；这里用同步写入的 `cardMorph.morph`
                                // 先把真实页面藏住，避免详情页先闪现在终点。
                                .opacity(mediaPageOpacity)
                                .allowsHitTesting(mediaHero == nil)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .onPreferenceChange(MediaCardFrameKey.self) { frames in
                        // 只收**当前页**那一端的测量。换页那一拍离场的卡片还会报一次
                        // 被压扁的矩形（详情页退场时实测 444x124），收进来就会污染下一段
                        // 转场的起点。
                        var accepted = false
                        let reverseRunning = mediaHero?.toDetail == false
                        for (isDetail, rect) in frames where rect.width > 1 && rect.height > 1 {
                            // 反向第一帧概览页还没展开，量到的是窄排卡片，不能覆盖已保存的宽排目标。
                            if reverseRunning, !isDetail { continue }
                            cardMorph.frames[isDetail] = rect
                            cardMorph.framePanelWidths[isDetail] = panelDisplayWidth
                            accepted = true
                        }
                        if accepted { scheduleMediaHeroStart() }
                    }
                    .onPreferenceChange(MediaCardPartFrameKey.self) { partsByDetail in
                        guard !partsByDetail.isEmpty else { return }
                        let reverseRunning = mediaHero?.toDetail == false
                        for (isDetail, parts) in partsByDetail where !parts.isEmpty {
                            if reverseRunning, !isDetail {
                                guard panelWidth >= 700 else { continue }
                                if mediaHeroStartedAt == nil {
                                    cardMorph.mediaParts[false] = parts
                                } else {
                                    adoptReverseParts(parts)
                                }
                                continue
                            }
                            cardMorph.mediaParts[isDetail] = parts
                        }
                        scheduleMediaHeroStart()
                    }
                    .onChange(of: selectedWidget) { _, widget in
                        if widget != nil, widget != .media, mediaHero != nil {
                            cancelMediaHero()
                        }
                    }
                    .onChange(of: heroProgress) { _, progress in
                        // 第一帧真实位移时才切顶部选中胶囊，和面板/卡片同一帧。
                        if navSelectionIsCustom, progress > 0.001 {
                            navSelectionIsCustom = false
                            navSelectionWidget = selectedWidget
                        }
                        // 必须等进度真正到 1 再交叉淡入/落位。固定 0.42s 计时在主线程
                        // 忙的时候会早到，卡片还没缩到终点就开始往左滑。
                        if progress >= 0.999 { finishMediaHeroWhenReady() }
                    }
                    .onReceive(Self.mediaHeroFinishTicker) { date in
                        advanceMediaHeroFinish(at: date)
                    }
                }
                .padding(ExpandedPanelLayout.outerPadding)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: PanelContentHeightKey.self, value: ExpandedPanelMeasurement(
                            width: panelWidth,
                            height: geometry.size.height + ExpandedPanelLayout.headerHeight + headerTopInset
                                + (layoutEditor.isEditing ? editorToolbarHeight : 0),
                            selectedWidget: selectedWidget,
                            enabledWidgets: enabledWidgets,
                            layoutSignature: layoutSignature,
                            isEditingLayout: layoutEditor.isEditing
                        ))
                    }
                }
            }
            // 隐藏滚动条，避免传统 scroller 占用 17pt 宽度导致正文按“滚动条宽度”
            // 反复重排：窄面板下曾在 400pt 高时量出 1063pt、放大窗口后又缩回 929pt。
            .scrollIndicators(.never)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("expandedPanelBody")
            .expandedPanelDebugFrame(id: "expandedPanelBody")
            .onPreferenceChange(PanelContentHeightKey.self) { measurement in
                if let measurement { onMeasurement(measurement) }
            }
        }
        .frame(width: panelDisplayWidth, alignment: .center)
        mediaHeroOverlay
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .zIndex(4)
        }
        // 几何与英雄层都放在面板根坐标里：它不随 ScrollView 的 contentOffset 移动。
        .coordinateSpace(name: Self.cardSpace)
        .expandedPanelDebugCoordinateSpace()
        .onPreferenceChange(PanelEditorToolbarHeightKey.self) { height in
            guard height.isFinite, height >= 0, abs(editorToolbarHeight - height) > 0.5 else { return }
            editorToolbarHeight = height
        }
        .onAppear { handleEditRequest() }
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
        .onDisappear { onEditingChanged(false); onInteractionChanged(false); onLinksPresentationChanged(false) }
        .popover(isPresented: $showsLayoutLibrary) {
            if let layoutProfiles {
                PanelLayoutLibraryView(store: layoutProfiles, currentLayout: layoutEditor.draft,
                    isEditing: true, hasUnsavedChanges: layoutEditor.hasChanges,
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
            if showsLayoutLibrary { showsLayoutLibrary = false }
            else if layoutEditor.isEditing { layoutEditor.cancel() }
            else if selectedWidget != nil { select(nil) }
            else { onClose() }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            if headerTopInset > 0 {
                Color.clear
                    .frame(height: headerTopInset)
                    .allowsHitTesting(false)
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    if deadZone.isPresent && headerTopInset == 0 {
                        let sideWidth = max(0, (geometry.size.width - ExpandedPanelLayout.outerPadding * 2 - deadZone.width) / 2)
                        navigation.frame(width: sideWidth, alignment: .leading)
                        NotchDeadZoneSpacer(zone: deadZone)
                        toolbarActions.frame(width: sideWidth, alignment: .trailing)
                    } else {
                        HStack(spacing: IslandTokens.Spacing.compact) {
                            navigation
                            toolbarActions
                        }
                    }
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

    private var navigation: some View {
        Group {
            if usesCompactDetailHeader {
                navigationMenu
            } else {
                // 概览与详情使用**同一棵**导航树：标签不增不减，布局不重建。
                // 选中胶囊用 matchedGeometryEffect 在「概览 → 媒体」之间连续滑动，
                // 这样顶部选中态和下方卡片走同一条 0.42s 曲线，不会抢先跳到终点。
                navigationButtons(showsTitles: true)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 与 MediaCardHeroView 的 `1 - (1-t)^3` 完全同一条曲线，
        // 顶部胶囊的位移和下方卡片的位移看起来是同一个动作。
        .animation(shouldReduceMotion ? nil : .timingCurve(0.33, 1, 0.68, 1,
                                                          duration: IslandMotion.mediaHeroDuration),
                   value: navSelectionWidget)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expandedPanelNavigation")
        .disabled(layoutEditor.isEditing)
        .expandedPanelDebugFrame(id: "expandedPanelNavigation")
    }

    private func navigationButtons(showsTitles: Bool) -> some View {
        HStack(spacing: IslandTokens.Spacing.tight) {
            navigationButton(title: L10n.panelOverview, icon: "square.grid.2x2", widget: nil, showsTitle: showsTitles)
            ForEach(navigationWidgets, id: \.self) { widget in
                navigationButton(title: widget.localizedName, icon: widget.icon, widget: widget, showsTitle: showsTitles)
            }
        }
    }

    private var navigationMenu: some View {
        Menu {
            Picker(L10n.panelNavigation, selection: selectionBinding) {
                Label(L10n.panelOverview, systemImage: "square.grid.2x2").tag(nil as Widget?)
                ForEach(navigationWidgets, id: \.self) { widget in
                    Label(widget.localizedName, systemImage: widget.icon).tag(Optional(widget))
                }
            }
        } label: {
            HStack(spacing: IslandTokens.Spacing.inline) {
                Image(systemName: selectedWidget?.icon ?? "square.grid.2x2")
                Image(systemName: "chevron.down")
                    .font(.system(size: IslandTokens.Font.micro, weight: .semibold))
            }
            .font(.system(size: IslandTokens.Font.body, weight: .medium))
            .frame(width: 36, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.panelNavigation)
        .accessibilityLabel(L10n.panelNavigation)
    }

    /// 隐藏的工具仍可从任务记录打开；进入详情后临时保留其导航入口。
    private var navigationWidgets: [Widget] {
        guard let selectedWidget, !enabledWidgets.contains(selectedWidget) else { return enabledWidgets }
        return enabledWidgets + [selectedWidget]
    }

    private func navigationButton(title: String, icon: String, widget: Widget?, showsTitle: Bool) -> some View {
        let selection = navSelectionIsCustom ? navSelectionWidget : selectedWidget
        let isSelected = selection == widget
        return Button { select(widget) } label: {
            HStack(spacing: IslandTokens.Spacing.inline) {
                Image(systemName: icon)
                if showsTitle { Text(title) }
            }
            .font(.system(size: IslandTokens.Font.body, weight: .medium))
            .padding(.horizontal, showsTitle ? 8 : 0)
            .frame(minWidth: 28, minHeight: 28)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: IslandTokens.Radius.control)
                        .fill(IslandStyle.insetFill(for: colorScheme))
                        .matchedGeometryEffect(id: "navSelection", in: navSelectionNamespace)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: IslandTokens.Radius.control))
            .fixedSize()
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier(widget == nil ? "expandedPanelOverview" : "expandedPanelNav-\(widget!.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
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
                PanelDashboardGrid(
                    configuration: Binding(get: { dashboardConfiguration }, set: { if layoutEditor.isEditing { layoutEditor.draft = $0 } }),
                    selection: $layoutSelection, width: max(1, pageWidth - ExpandedPanelLayout.outerPadding * 2),
                    isEditing: layoutEditor.isEditing, summary: moduleSummary, moduleFill: moduleFill,
                    moduleOpacity: { id in
                        // 反向扩张时媒体槽整个让给居中的英雄卡；此时若只藏卡片、
                        // 留下模块底板，左侧会出现一块空黑框。等英雄卡落位后再整体恢复。
                        id == .media && hidesOverviewMediaCard ? 0 : 1
                    },
                    fitsContent: usesDefaultContentFit
                ) { item, size in moduleView(item.id, size: size) }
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
        let card = widgetView(for: widget, isDetail: true)
            .padding(ExpandedPanelLayout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(moduleFill, in: RoundedRectangle(cornerRadius: IslandTokens.Radius.sheet))
        return Group {
            if widget == .media {
                card
                    // 上报器必须在 `CardMorphIn` **外面**：`scaleEffect` 会缩放子树，
                    // 挂在里面量到的是渲染后的矩形，缓存下来就成了下一段动画的错误起点。
                    .modifier(CardMorphIn(source: cardMorph.source(forDetail: true)))
                    .modifier(MediaCardFrameReporter(isDetail: true))
            } else {
                card
            }
        }
    }

    // MARK: - 换页

    /// 换页时给卡片英雄转场准备源矩形。
    ///
    /// 必须**先**写形变、**再**改 `selectedWidget`，两处在同一个 runloop 里 SwiftUI 会合并成
    /// 一次求值，详情卡片首帧就带着正确的 source；晚一拍补的话首帧已经是终态，动画整段不会出现。
    private func select(_ widget: Widget?) {
        guard widget != selectedWidget else { return }
        if widget == nil, notesManager.isEditing, !notesManager.closeEditor() { return }
        let previous = selectedWidget
        let morph = cardMorph.beginTransition(toDetail: widget == .media ? true : (widget == nil ? false : nil),
                                              sourcePanelWidth: panelWidth)
        if morph != nil {
            navSelectionWidget = previous
            navSelectionIsCustom = true
        } else {
            navSelectionWidget = widget
            navSelectionIsCustom = false
        }
        // 反向第一帧 `mediaHero` 还没建立，概览页会先整页出现一帧。这里同步压住，
        // 等 `beginMediaHero` 的时钟接管后再展开。
        if previous == .media && widget == nil, morph != nil {
            overviewRevealSuppressed = true
        }
        // 必须在改 `selectedWidget` 之前把英雄层状态写进去：否则新详情页会先以
        // `mediaHero == nil`、opacity 1 渲染一帧，直接闪现在终点，随后再跳回源矩形。
        if let morph, let source = morph.sourceGeometry, !shouldReduceMotion {
            beginMediaHero(source: source, toDetail: morph.toDetail,
                           sourcePanelWidth: morph.sourcePanelWidth)
        }
        selectedWidget = widget
    }

    /// 菜单里的 Picker 只能拿到 Binding，套一层让选择走同一条路径。
    private var selectionBinding: Binding<Widget?> {
        Binding(get: { selectedWidget }, set: { select($0) })
    }

    // MARK: - 媒体卡片英雄转场

    /// 从共享几何起跳。物理页面会先隐藏，英雄层在源矩形上接管；
    /// 详情页仍在后台完成布局，所以目标矩形一到就能继续。
    private func beginMediaHero(source: MediaCardGeometry,
                                toDetail: Bool,
                                sourcePanelWidth: CGFloat?) {
        guard !shouldReduceMotion, source.card.width > 1, source.card.height > 1 else {
            cancelMediaHero()
            return
        }
        mediaHeroToken += 1
        let token = mediaHeroToken
        mediaHeroStarted = false
        mediaHeroIsFinishing = false
        mediaHeroFinishStartedAt = nil
        mediaHeroFinishToken = mediaHeroToken
        mediaHeroRealCardVisible = false
        mediaHeroLandingOffset = 0
        mediaHeroFinishArmed = false
        onMediaHeroArmed()
        // 反向（详情→概览）的目标卡片必须用离开概览时保存的宽排几何：
        // 反向第一帧概览页还会按窄宽度排一次，现量会把目标量成一张窄卡。
        let knownTarget = toDetail ? nil : cardMorph.overviewGeometry
        var startGeometry = source
        if toDetail, let sourcePanelWidth {
            startGeometry = source.offsetBy(dx: sourcePanelWidth / 2 - source.card.midX)
        }
        if !toDetail {
            // 反向必须用概览页在 800 宽下重新排出来的内部矩形；旧缓存来自
            // 打开详情前的高度，封面会大 10%、位置偏 12pt。清掉后等新测量再起跳。
            cardMorph.mediaParts[false] = [:]
            overviewMediaAmbientOpacity = 1
        }
        mediaHero = MediaHeroTransition(source: startGeometry,
                                        sourcePanelWidth: sourcePanelWidth ?? panelWidth,
                                        target: knownTarget ?? startGeometry,
                                        targetReady: knownTarget != nil,
                                        targetPanelWidth: toDetail ? nil : cardMorph.overviewPanelWidth,
                                        toDetail: toDetail)
        mediaHeroOverlayOpacity = 1
        // 反向时概览页从第一帧就可见，并随面板宽度连续展开；正向仍由英雄层接管。
        mediaHeroPageOpacity = toDetail ? 0 : 1

        if knownTarget != nil {
            scheduleMediaHeroStart()
        } else {
            // 目标端测量通常在同一轮布局里到达；给它一个短窗口，免得测量失败时页面一直透明。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [self] in
                guard token == mediaHeroToken, !mediaHeroStarted else { return }
                cancelMediaHero()
            }
        }
    }

    /// 从 preference 回调里改状态会撞上 SwiftUI 的“view update 中修改状态”，
    /// 而且同一轮插入的英雄层不会被渲染在 progress 0；必须隔一个 runloop 再起跳，
    /// 否则封面/卡片会直接出现在终点，看起来就是“闪现”。
    private func scheduleMediaHeroStart() {
        DispatchQueue.main.async { [self] in
            startMediaHeroIfReady()
        }
    }

    /// 反向落位用的是概览页最终布局里量出来的内部矩形。旧缓存可能来自打开详情前的
    /// 另一次高度，封面/标题会停在偏下 12pt 的位置；起跳前收到新测量就换掉。
    private func adoptReverseParts(_ parts: [MediaCardPart: CGRect]) {
        guard panelWidth >= 700,
              let started = mediaHeroStartedAt,
              Date().timeIntervalSince(started) < 0.15,
              var hero = mediaHero else { return }
        guard hero.target.parts != parts else { return }
        hero.target = MediaCardGeometry(card: hero.target.card, parts: parts)
        mediaHero = hero
    }

    /// 两端几何都齐了才开始。由卡片/内部元素 preference 共同调用。
    private func startMediaHeroIfReady() {
        guard var hero = mediaHero, !mediaHeroStarted,
              let target = cardMorph.mediaGeometry(forDetail: hero.toDetail),
              target.card.width > 1, target.card.height > 1 else { return }

        if !hero.targetReady {
            hero.target = target
            hero.targetPanelWidth = cardMorph.framePanelWidths[hero.toDetail] ?? panelDisplayWidth
            hero.targetReady = true
        } else if !hero.toDetail {
            hero.target = target
            hero.targetPanelWidth = cardMorph.framePanelWidths[false] ?? panelDisplayWidth
        }
        mediaHero = hero
        mediaHeroStarted = true
        mediaHeroStartedAt = Date()
        onMediaHeroStarted()

        // 视觉进度由 TimelineView 在渲染层逐帧读取时钟计算，不再依赖 state 每帧重算 body。

        // 进度由外壳的统一时钟驱动，英雄层只负责按同一进度绘制；
        // 父视图负责在弹簧结束后让真实页面交叉淡入。
        scheduleMediaHeroFinish(token: mediaHeroToken)
    }

    private func scheduleMediaHeroFinish(token: Int) {
        mediaHeroFinishArmed = true
        // 兜底：若进度回调因窗口迁移断掉，至少不会把英雄层永久挂住。
        DispatchQueue.main.asyncAfter(deadline: .now() + IslandMotion.mediaHeroDuration + 1.2) { [self] in
            guard token == mediaHeroToken, mediaHeroStarted, mediaHero != nil else { return }
            finishMediaHero(token: token)
        }
    }

    private func finishMediaHeroWhenReady() {
        guard mediaHeroFinishArmed, mediaHeroStarted, heroProgress >= 0.999,
              let token = Optional(mediaHeroToken) else { return }
        mediaHeroFinishArmed = false
        finishMediaHero(token: token)
    }

    /// 终点已经由英雄层画好；真实页面在最后 0.16s 淡入，附加信息（进度、歌词）跟着出现。
    private func finishMediaHero(token: Int) {
        guard token == mediaHeroToken, mediaHero != nil, !mediaHeroIsFinishing else { return }
        mediaHeroFinishArmed = false
        mediaHeroFinishToken = token
        mediaHeroFinishStartedAt = Date()
        mediaHeroIsFinishing = true
        if mediaHero?.toDetail == false {
            mediaHeroPageOpacity = 1
            // 页面展开 0.42s 后开始，0.30s 完成；英雄卡第 0.72s 才开始落位。
            // 真实卡在落位后段出现，等英雄层淡出时已经压在下面。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { [self] in
                guard mediaHeroToken == token else { return }
                // 英雄层落点已经和真实模块对齐；同一拍切换，避免交叉淡入出现双标题。
                mediaHeroRealCardVisible = true
                mediaHeroOverlayOpacity = 0
                // 真实模块先以纯色底板接手（和英雄层完全一致），下一拍再淡入
                // 封面取色 ambient；这样硬切那一帧不会整块变亮。
                overviewMediaAmbientOpacity = 0
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.28)) { overviewMediaAmbientOpacity = 1 }
                }
            }
        }
    }

    /// 自己按 120Hz 推进落位，不依赖 SwiftUI 对 derived state 的插值。
    /// 英雄层和概览页共享同一进度，因此每一帧两张卡的位置完全一致。
    private func advanceMediaHeroFinish(at date: Date) {
        guard mediaHeroIsFinishing,
              mediaHeroFinishToken == mediaHeroToken,
              let startedAt = mediaHeroFinishStartedAt else { return }
        let raw = min(max(date.timeIntervalSince(startedAt) / 0.46, 0), 1)
        let eased = raw * raw * (3 - 2 * raw)
        _ = eased
        if raw >= 1 { completeMediaHeroFinish() }
    }

    private func completeMediaHeroFinish() {
        guard mediaHeroFinishToken == mediaHeroToken else { return }
        mediaHeroIsFinishing = false
        mediaHeroFinishStartedAt = nil
        mediaHero = nil
        mediaHeroStarted = false
        navSelectionIsCustom = false
        onMediaHeroEnded()
        cardMorph.morph = nil
        mediaHeroOverlayOpacity = 1
        mediaHeroPageOpacity = 1
        mediaHeroRealCardVisible = false
        mediaHeroStartedAt = nil
        overviewRevealSuppressed = false
        mediaHeroLandingOffset = 0
    }

    private func cancelMediaHero() {
        mediaHeroToken += 1
        mediaHeroStarted = false
        mediaHeroFinishArmed = false
        mediaHeroIsFinishing = false
        mediaHeroFinishStartedAt = nil
        navSelectionIsCustom = false
        onMediaHeroEnded()
        mediaHero = nil
        mediaHeroOverlayOpacity = 1
        mediaHeroPageOpacity = 1
        mediaHeroRealCardVisible = false
        mediaHeroStartedAt = nil
        overviewRevealSuppressed = false
        mediaHeroLandingOffset = 0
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
            MediaWidgetView(mediaManager: mediaManager, isDetail: isDetail, onShowAll: { select(.media) })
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
            TrayWidgetView(trayManager: trayManager, isDetail: isDetail, onShowAll: { select(.tray) })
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
        select(nil)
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
            MediaWidgetView(mediaManager: mediaManager, isDetail: false, onShowAll: { select(.media) }, availableHeight: size.height, ambientOpacity: overviewMediaAmbientOpacity)
                .opacity(hidesOverviewMediaCard ? 0 : 1)
                .environment(\.mediaAmbientAnimationEnabled,
                    ambientAnimationEnabled && visibleModuleIDs.contains(.media) && !layoutEditor.isEditing)
                // 概览端的矩形上报 + 反向变形（从详情卡片缩回网格位置）。
                // 只在非编辑态挂，避免布局编辑器里的预览卡跟着动。
                .modifier(CardMorphIn(source: layoutEditor.isEditing ? nil
                    : cardMorph.source(forDetail: false)))
                .modifier(MediaCardFrameReporter(isDetail: false, enabled: !layoutEditor.isEditing))
        case .calendar:
            CalendarWidgetView(calendarManager: calendarManager, recenterTrigger: $calendarRecenterTrigger,
                onStartFocus: onStartFocus, isDetail: false, onShowAll: { select(.calendar) }, availableHeight: size.height)
        case .notes:
            NotesWidgetView(notesManager: notesManager, isDetail: false, onShowAll: { select(.notes) },
                onInteractionChanged: { reportModuleInteraction(.notes, active: $0) }, availableHeight: size.height)
        case .tray:
            TrayWidgetView(trayManager: trayManager, isDetail: false, onShowAll: { select(.tray) }, availableHeight: size.height)
        case .currentTask, .recentTasks:
            FocusSessionView(manager: focusSessionManager, historyDisplayLimit: historyDisplayLimit,
                trayFileCount: trayManager.files.count, onCreateLinkedNote: onCreateLinkedNote,
                onLinkTrayFiles: onLinkTrayFiles, onEndSession: onEndSession, showHistory: true,
                onOpenNote: onOpenNote, onOpenFile: onOpenFile,
                onInteractionChanged: { reportModuleInteraction(id, active: $0) },
                onLinksPresentationChanged: { reportModuleLinks(id, active: $0) },
                section: id == .currentTask ? .currentTask : .recentTasks, availableHeight: size.height,
                resources: focusResources, pendingTasks: pendingTasks)
        }
    }

}

/// 媒体卡片两端的矩形上报。两端都量同一个窗口坐标系，换页时才能互相换算。
private struct MediaCardFrameReporter: ViewModifier {
    let isDetail: Bool
    var enabled = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.background {
                GeometryReader { geometry in
                    Color.clear.preference(key: MediaCardFrameKey.self,
                                           value: [isDetail: geometry.frame(in: .named(ExpandedPanelView.cardSpace))])
                }
            }
        } else {
            content
        }
    }
}

private struct MediaCardFrameKey: PreferenceKey {
    static var defaultValue: [Bool: CGRect] = [:]
    static func reduce(value: inout [Bool: CGRect], nextValue: () -> [Bool: CGRect]) {
        value.merge(nextValue()) { _, next in next }
    }
}

/// 换页时的卡片英雄转场：把卡片**从源矩形缩放到自身矩形**。
///
/// 为什么不用 `matchedGeometryEffect`：这里的网格是自定义 `Layout`（`PanelDashboardLayout`
/// 直接 `place` 到算好的 frame），几何效果不会插值；实测详情卡片在换页那一帧就是终态尺寸，
/// 只有原点是瞬移的。而且它需要换页过程带 `withAnimation`，那会把面板宽度也做成弹簧，
/// 新页面的测量会被 `ExpandedPanelMeasurement.matches` 的 0.5pt 门限挡掉（1.4.2 的闪烁根因）。
///
/// 这里改成完全显式：源矩形由换页入口记录，目标就是卡片自己的**布局矩形**，
/// 插值只落在渲染层（`scaleEffect` + `offset` 不参与布局）。
///
/// 三个必须踩过的坑：
///   1. 偏移要按**实时**布局矩形算，不能冻结一份。窗口比内容矮的那一瞬整页会被顶上去
///      47pt，冻结基线的话布局一落位，卡片就被"布局位移 + 旧偏移"顶出去。
///   2. 两端必须量在**面板内容区**坐标系（`cardSpace`）里，不能用 `.global`：后者是窗口内
///      坐标，窗口换页时居中缩放（800 ⇄ 460），同一段矩形在两种宽度下差 170pt，
///      反向转场会从错的位置起飞。
///   3. 量布局矩形必须挂在变换**外面**（`.background` 在 `.scaleEffect` 之后），
///      挂在里面量到的是缩放/位移后的矩形，反过来改写缩放比会形成反馈。
private struct CardMorphIn: ViewModifier {
    let source: CGRect?
    var space: String = ExpandedPanelView.cardSpace

    /// 卡片的布局矩形：不做转场时它会待的地方。
    @State private var layout: CGRect = .zero
    @State private var progress: CGFloat = 0
    @State private var started = false
    /// 起跳闸门令牌：布局每变一次就换号，旧的那次起跳作废。
    @State private var gate = 0
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    func body(content: Content) -> some View {
        // 变换放在**内层**：`scaleEffect`/`offset` 只作用在 ZStack 的孩子身上，外层矩形
        // 不受影响。串在一起的话量到的是缩放后的矩形，缓存下来就是下一段转场的错误起点。
        ZStack(alignment: .topLeading) {
            content
                .scaleEffect(x: scaleX, y: scaleY, anchor: .topLeading)
                .offset(x: offsetX, y: offsetY)
        }
        .background {
            GeometryReader { geometry in
                let rect = geometry.frame(in: .named(space))
                Color.clear
                    .onAppear { update(rect) }
                    .onChange(of: rect) { _, newValue in update(newValue) }
            }
        }
        // 源矩形出现之前按终态画会闪一帧，先藏着。通常同一帧就量好了。
        .opacity(source != nil && layout.width <= 1 ? 0 : 1)
        .onChange(of: source) { _, newValue in
            guard newValue == nil else { return }
            // 两段转场之间复位，下一次才开始重新起跳。
            started = false
            progress = 0
        }
    }

    private var scaleX: CGFloat { scale(from: source?.width, to: layout.width) }
    private var scaleY: CGFloat { scale(from: source?.height, to: layout.height) }

    /// 起止尺寸之比按**同一条轴**换算：宽度比给 x、高度比给 y，不能混用（混用会把卡片画高）。
    private func scale(from start: CGFloat?, to end: CGFloat) -> CGFloat {
        guard let start, start > 0, end > 1 else { return 1 }
        let ratio = start / end
        return ratio + (1 - ratio) * progress
    }

    private var offsetX: CGFloat { offset(from: source?.minX, to: layout.minX) }
    private var offsetY: CGFloat { offset(from: source?.minY, to: layout.minY) }

    /// `progress == 0` 时把它顶到源矩形原点，`1` 时归零（卡片回到自己的布局位置）。
    private func offset(from start: CGFloat?, to end: CGFloat) -> CGFloat {
        guard let start else { return 0 }
        return (start - end) * (1 - progress)
    }

    private func update(_ rect: CGRect) {
        guard rect.width > 1, rect.height > 1, rect != layout else { return }
        layout = rect
        guard source != nil, !systemReduceMotion else {
            progress = 1
            return
        }
        guard !started else { return }
        // 换页那一两帧布局还在动（窗口比内容矮，整页先被顶上去 47pt 再落回），
        // 这时量到的原点不是终点。等本轮 runloop 里布局不再变再起跳：
        // 偏移是拿**实时** `layout` 抵消的，等多久卡片都稳稳贴在源矩形上。
        gate += 1
        let token = gate
        DispatchQueue.main.async {
            guard token == gate, !started, source != nil else { return }
            started = true
            progress = 0
            withAnimation(IslandMotion.panelSwitch.animation) { progress = 1 }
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

/// 媒体卡片在「概览网格」与「详情页」两端的矩形，以及本次换页的形变起点。
///
/// 为什么要有这个共享对象：换页的入口有两个（面板内部的 `select`、外壳
/// `NotchContentView` 直接改绑定）。两端矩形的测量结果住在面板里，而外壳改绑定的时候
/// 面板还没机会插入一句「记下源矩形」。把状态提到外面后，外壳可以先 `beginTransition`
/// 再改 `selectedWidget`——同一个 runloop 内 SwiftUI 合并成一次求值，新页面首帧就带着
/// 正确的 source。晚一拍再补的话首帧已经画成终态，整段动画都不会出现。
@MainActor
final class PanelCardMorphStore: ObservableObject {
    struct Morph: Equatable {
        let source: CGRect
        let sourceGeometry: MediaCardGeometry?
        /// 源端几何测量时所在的内容宽度。换页后内容会按新宽度居中，
        /// 需要用它把源矩形补到新的内容坐标系。
        let sourcePanelWidth: CGFloat?
        /// 反向换页的目标端几何。反向时目标页会先以旧宽度窄排一帧，
        /// 不能现量现用，必须在离开概览时就把宽排几何存下来。
        let targetGeometry: MediaCardGeometry?
        let targetPanelWidth: CGFloat?
        let toDetail: Bool
    }

    /// key 用 `isDetail` 区分：false 是概览网格里的卡片，true 是详情页里的卡片。
    @Published var frames: [Bool: CGRect] = [:]
    /// 每端卡片矩形测量时所在的面板显示宽度，用于把矩形换算到当前宽度。
    @Published var framePanelWidths: [Bool: CGFloat] = [:]
    /// 最近一次完整展开的概览几何。反向换页时页会先窄排一帧，必须用这份宽排几何。
    @Published var overviewGeometry: MediaCardGeometry?
    @Published var overviewPanelWidth: CGFloat?
    /// 媒体卡内部的封面/信息/控制矩形，坐标系是 `MediaWidgetView` 的局部坐标。
    @Published var mediaParts: [Bool: [MediaCardPart: CGRect]] = [:]
    @Published var morph: Morph?

    /// 换页前调用。`toDetail` 为 nil 表示这次不是媒体卡片的进出（例如切到日历）。
    @discardableResult
    func beginTransition(toDetail: Bool?, sourcePanelWidth: CGFloat? = nil) -> Morph? {
        switch toDetail {
        case .some(true):
            let geometry = mediaGeometry(forDetail: false)
            overviewGeometry = geometry
            overviewPanelWidth = framePanelWidths[false]
            morph = frames[false].map {
                Morph(source: $0, sourceGeometry: geometry,
                      sourcePanelWidth: sourcePanelWidth,
                      targetGeometry: nil, targetPanelWidth: nil,
                      toDetail: true)
            }
        case .some(false):
            let geometry = mediaGeometry(forDetail: true)
            morph = frames[true].map {
                Morph(source: $0, sourceGeometry: geometry,
                      sourcePanelWidth: sourcePanelWidth,
                      targetGeometry: overviewGeometry,
                      targetPanelWidth: overviewPanelWidth,
                      toDetail: false)
            }
        case .none:
            morph = nil
        }
        // 弹簧收敛后清掉，避免之后的布局变化把卡片重新拉回源矩形。
        let result = morph
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.morph = nil }
        return result
    }

    /// 该端卡片这次是否要做入场形变。
    func source(forDetail isDetail: Bool) -> CGRect? {
        guard let morph, morph.toDetail == isDetail else { return nil }
        return morph.source
    }

    /// 把局部元素矩形换算到面板内容区坐标。卡片内容相对卡片外框有 `cardPadding`。
    func mediaGeometry(forDetail isDetail: Bool) -> MediaCardGeometry? {
        guard let card = frames[isDetail], card.width > 1, card.height > 1,
              let localParts = mediaParts[isDetail], !localParts.isEmpty else { return nil }
        let contentOrigin = CGPoint(
            x: card.minX + ExpandedPanelLayout.cardPadding,
            y: card.minY + ExpandedPanelLayout.cardPadding
        )
        let parts = localParts.mapValues {
            $0.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y)
        }
        return MediaCardGeometry(card: card, parts: parts)
    }
}

/// 概览组件展开：面板扩张完成后，整页从中心按 0.2→1 等比展开。
/// 用 TimelineView 直接读时钟，避免主线程忙时 body 只渲染首尾两帧。
private struct TimedOverviewReveal<Content: View>: View {
    let start: Date?
    let landingDistance: CGFloat
    let transitioning: Bool
    @ViewBuilder let content: Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: start == nil)) { context in
            let elapsed = start.map { context.date.timeIntervalSince($0) } ?? 0
            let raw = start == nil ? (transitioning ? 0 : 1) : min(max((elapsed - 0.42) / 0.30, 0), 1)
            let eased = 1 - pow(1 - raw, 3)
            // 前 0.42s 英雄卡先缩到网格尺寸，概览整页保持隐藏；随后整排从右侧
            // 滑进，媒体槽始终在英雄卡下面，日历和托盘和卡片一起向左移动。
            content
                .offset(x: (transitioning ? landingDistance : 0) * (1 - eased))
                .opacity(start == nil ? (transitioning ? 0 : 1) : min(max((elapsed - 0.42) / 0.04, 0), 1))
        }
    }
}

/// 英雄卡：0.42s 缩到网格尺寸；同时向左滑 264pt，和概览整排同速，
/// 所以卡片始终压在媒体槽上，不会经过日历。
private struct TimedMediaHero: View {
    let mediaManager: MediaManager
    let transition: MediaHeroTransition
    let panelWidth: CGFloat
    let displayedPanelWidth: CGFloat
    let fill: Color
    let start: Date?
    let landingDistance: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: start == nil)) { context in
            let elapsed = start.map { context.date.timeIntervalSince($0) } ?? 0
            let shrinkRaw = min(max(elapsed / IslandMotion.mediaHeroDuration, 0), 1)
            let shrinkEased = 1 - pow(1 - shrinkRaw, 3)
            let slideRaw = min(max((elapsed - 0.42) / 0.30, 0), 1)
            let slideEased = 1 - pow(1 - slideRaw, 3)
            MediaCardHeroView(mediaManager: mediaManager,
                              transition: transition,
                              panelWidth: panelWidth,
                              displayedPanelWidth: displayedPanelWidth,
                              fill: fill,
                              progress: shrinkEased)
                .modifier(HorizontalShift(shift: -landingDistance * slideEased))
        }
    }
}

/// 用可动画的 modifier 保证位移按帧插值，而不是跟随 state 一帧跳到终点。
private struct HorizontalShift: AnimatableModifier {
    var shift: CGFloat
    var animatableData: CGFloat {
        get { shift }
        set { shift = newValue }
    }
    func body(content: Content) -> some View {
        content.offset(x: shift)
    }
}
