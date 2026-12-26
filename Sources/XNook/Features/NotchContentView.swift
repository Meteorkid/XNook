import SwiftUI
import EventKit

/// 灵动岛状态
enum IslandState: Equatable {
    case collapsed
    case expanded
}

/// Notch 主内容视图 - 与 X Island 保持一致的灵动岛风格
struct NotchContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var mediaManager: MediaManager
    /// 实时字幕。系统音频捕获是进程级独占资源，因此固定指向共享实例。
    @State private var captionManager = CaptionManager.shared
    @State private var calendarManager: CalendarManager
    @State private var notesManager: NotesManager
    @State private var trayManager: TrayManager
    @State private var focusSessionManager: FocusSessionManager
    @State private var focusResources: FocusResourceCoordinator
    @State private var activityCoordinator: PanelActivityCoordinator
    @State private var taskInbox: PendingTaskCoordinator?
    @State private var quickCapture = QuickCapture()
    @State private var deadlineMonitor: FocusDeadlineMonitor?
    private let expandedContentOnly: Bool
    private let enabledWidgetsOverride: [WidgetType]?
    /// 网页链接面板展开期间不得自动收起，否则编辑中的内容会丢失。
    @State private var isTaskLinksPresented = false

    @State private var state: IslandState = .collapsed
    @State private var showContent = false
    @State private var cachedExpandedShapeHeight: CGFloat = 220
    /// 媒体卡片换页形变（两端矩形 + 本次起点），面板与外壳共用。
    @StateObject private var cardMorph = PanelCardMorphStore()
    @State private var selectedWidget: WidgetType?
    @State private var panelLayoutStore = PanelLayoutStore()
    @State private var pluginStore: PanelPluginStore
    @State private var pluginSession: PanelPluginSession?
    @State private var isEditingPanelLayout = false
    @State private var editingViewportHeight: CGFloat?
    @State private var layoutEditRequest = 0
    private var enabledWidgets: [WidgetType] {
        enabledWidgetsOverride ?? panelLayoutStore.configuration.visibleItems.compactMap { WidgetType(rawValue: $0.id.rawValue) }
    }
    private var panelMeasurementSignature: String {
        Self.normalPanelMeasurementSignature(layoutStore: panelLayoutStore,
            automaticallyFit: PanelHeightMode.fitsDefaultContent(storedValue: panelHeightMode,
                legacyAutomaticallyFit: panelAutoSize), selectedWidget: selectedWidget)
            + (selectedWidget == nil ? pluginStore.library.overviewSignature : "")
    }
    @State private var expandedMeasurement: ExpandedPanelMeasurement?
    @State private var expandedResizeScheduled = false
    /// 最近一次被接受的实测内容高度。
    ///
    /// 换页瞬间旧的测量会因 `selectedWidget` 不匹配被丢弃，`height(...)` 于是回退到默认 400pt，
    /// 面板会先跳 400 再跳到真实高度（两段式）。用最后一次真实高度兜住这一帧。
    @State private var lastMeasuredPanelHeight: CGFloat?
    /// 换页缩小面板时，窗口需要临时保留的旧尺寸。
    /// 窗口若立刻收缩，正在做动画的形状会被裁掉一截；动画结束后再缩窗口（透明区域看不出变化）。
    @State private var panelResizeHold: CGSize?
    @State private var panelResizeHoldToken = 0
    @State private var availablePanelSize = CGSize(width: 1600, height: 900)
    @State private var isPanelInteractionActive = false
    @State private var hoverTimer: Timer?
    @State private var hoverPollGeneration = 0
    @State private var hoverPollingFast = false
    @State private var autoHideController = ExpandedAutoHideController()
    @State private var isWindowVisible = false
    @State private var lastCollapseAt: Date = .distantPast
    @State private var collapseAnimating = false
    /// 当前屏幕尺寸对应的动效档位，随窗口所在屏幕更新
    @State private var motionTier: IslandMotion.Tier = .regular
    private var motionPreset: IslandMotion.Preset { IslandMotion.preset(for: motionTier) }
    @State private var collapseGeneration = 0
    @State private var preparedHandoffGeneration: UInt64?
    @State private var handoffContentVisible = true
    @State private var handoffResizePending = false
    @State private var expandedByHover = false
    @State private var expandedAt: Date = .distantPast
    @State private var expandPending = false
    @State private var calendarRecenterTrigger = 0
    @State private var terminateObserver: NSObjectProtocol?
    /// 缓存 NotchWindow 引用，避免每次事件都全局查找
    @State private var notchWindow: NotchWindow?

    // 鼠标进入动效
    @State private var isHoveringPill = false
    @State private var jellyTrigger = false
    @State private var jellySettled = false
    @State private var previousMouseY: CGFloat = 0
    @State private var wasPointerInsidePillHitFrame = false

    // 防止快速晃动鼠标导致果冻动画错乱
    @State private var jellyGeneration: UInt = 0

    // 吸附效果
    @State private var magneticOffset: CGSize = .zero
    private static let magneticMaxOffset: CGFloat = 8
    private static let magneticRange: CGFloat = 80

    /// 透明光标：推入后隐藏系统光标
    private static let invisibleCursor: NSCursor = {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.clear.set()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return NSCursor(image: image, hotSpot: .zero)
    }()

    @AppStorage("panelWidth") private var panelWidth = SettingsDefaults.double(for: "panelWidth")
    @AppStorage("panelBaseHeight") private var panelBaseHeight = SettingsDefaults.double(for: "panelBaseHeight")
    @AppStorage("panelAutoSize") private var panelAutoSize = SettingsDefaults.bool(for: "panelAutoSize")
    @AppStorage("panelHeightMode") private var panelHeightMode = SettingsDefaults.string(for: "panelHeightMode")
    @AppStorage("islandBackgroundStyle") private var switchBackgroundStyle = SettingsDefaults.string(for: "islandBackgroundStyle")
    @AppStorage("jellyIntensity") private var jellyIntensity = SettingsDefaults.string(for: "jellyIntensity", fallback: "medium")

    /// 根据强度设置返回果冻缩放值
    private var jellyScale: (xPop: CGFloat, xSettle: CGFloat, yPop: CGFloat, ySettle: CGFloat) {
        switch jellyIntensity {
        case "weak":   return (0.97, 0.99, 1.10, 1.03)
        case "strong": return (0.90, 0.96, 1.40, 1.12)
        default:       return (0.94, 0.98, 1.25, 1.08) // medium
        }
    }
    @AppStorage("expandedInactivityAutoHideDelay") private var expandedInactivityAutoHideDelay = SettingsDefaults.double(for: "expandedInactivityAutoHideDelay")
    @AppStorage("hoverExitCollapseDelay") private var hoverExitCollapseDelay = SettingsDefaults.double(for: "hoverExitCollapseDelay")
    @AppStorage("hoverToExpandPanel") private var hoverToExpandPanel = SettingsDefaults.bool(for: "hoverToExpandPanel")
    @AppStorage("reduceMotion") private var reduceMotion = SettingsDefaults.bool(for: "reduceMotion")
    private var shouldReduceMotion: Bool { reduceMotion || systemReduceMotion }

    private var panelShapeAnimation: Animation? {
        shouldReduceMotion ? nil : IslandMotion.panelSwitch.animation
    }
    @AppStorage("showTickerLine") private var showTickerLine = SettingsDefaults.bool(for: "showTickerLine", fallback: true)
    @AppStorage("showLyrics") private var showLyrics = SettingsDefaults.bool(for: "showLyrics")
    @AppStorage("showLiveCaptions") private var showLiveCaptions = SettingsDefaults.bool(for: "showLiveCaptions")
    @AppStorage("activityNotificationsEnabled") private var activityNotificationsEnabled = SettingsDefaults.bool(for: "activityNotificationsEnabled")
    @AppStorage("tickerSpeed") private var tickerSpeed = SettingsDefaults.double(for: "tickerSpeed")
    @AppStorage("showNookFlowHistory") private var showNookFlowHistory = SettingsDefaults.bool(for: "showNookFlowHistory", fallback: true)
    @AppStorage("nookFlowHistoryDisplayLimit") private var nookFlowHistoryDisplayLimit = SettingsDefaults.int(for: "nookFlowHistoryDisplayLimit", fallback: FocusSessionView.defaultHistoryDisplayLimit)
    @State private var cachedGifData: Data?
    @State private var gifLoadGeneration = 0
    @State private var islandObscuredByNotch = false

    private var onSizeChange: ((CGFloat, CGFloat, Bool) -> Void)?

    @MainActor
    init(onSizeChange: ((CGFloat, CGFloat, Bool) -> Void)? = nil,
         mediaManager: MediaManager? = nil, calendarManager: CalendarManager? = nil,
         notesManager: NotesManager? = nil, trayManager: TrayManager? = nil,
         focusSessionManager: FocusSessionManager? = nil, enabledWidgets: [WidgetType]? = nil,
         expandedContentOnly: Bool = false, activityCoordinator: PanelActivityCoordinator? = nil,
         taskInbox: PendingTaskCoordinator? = nil, pluginStore: PanelPluginStore? = nil) {
        self.onSizeChange = onSizeChange
        _pluginStore = State(initialValue: pluginStore ?? PanelPluginStore())
        self.expandedContentOnly = expandedContentOnly
        enabledWidgetsOverride = enabledWidgets
        let notes = notesManager ?? NotesManager()
        let tray = trayManager ?? TrayManager()
        let activities = activityCoordinator ?? PanelActivityCoordinator()
        let focus = taskInbox?.focus ?? focusSessionManager ?? FocusSessionManager(onSessionEnded: { [weak activities] session in
            activities?.enqueue(.completedSession(session))
        })
        _mediaManager = State(initialValue: mediaManager ?? MediaManager())
        _calendarManager = State(initialValue: calendarManager ?? CalendarManager())
        _notesManager = State(initialValue: notes)
        _trayManager = State(initialValue: tray)
        _focusSessionManager = State(initialValue: focus)
        _focusResources = State(initialValue: FocusResourceCoordinator(manager: focus, notes: notes, tray: tray))
        _activityCoordinator = State(initialValue: activities)
        _taskInbox = State(initialValue: taskInbox ?? (expandedContentOnly ? nil : PendingTaskCoordinator(pending: PendingTaskManager(), focus: focus)))
        _deadlineMonitor = State(initialValue: expandedContentOnly ? nil : FocusDeadlineMonitor(
            currentSession: { [weak focus] in
                guard let focus, focus.storageError == nil else { return nil }
                return focus.activeSession
            },
            notificationsEnabled: { UserDefaults.standard.bool(forKey: "activityNotificationsEnabled") },
            emit: { [weak activities] event in activities?.enqueue(event) ?? false }
        ))
    }

    enum WidgetType: String, CaseIterable {
        case media
        case calendar
        case notes
        case tray

        var localizedName: String {
            switch self {
            case .media: return L10n.widgetMedia
            case .calendar: return L10n.widgetCalendar
            case .notes: return L10n.widgetNotes
            case .tray: return L10n.widgetTray
            }
        }

        var icon: String {
            switch self {
            case .media: return "play.fill"
            case .calendar: return "calendar"
            case .notes: return "note.text"
            case .tray: return "tray.full"
            }
        }

        /// 从 UserDefaults 读取已启用的 Widget 列表
        static var enabledWidgets: [WidgetType] {
            if let data = UserDefaults.standard.data(forKey: "enabledWidgets"),
               let enabled = try? JSONDecoder().decode(Set<String>.self, from: data) {
                return allCases.filter { enabled.contains($0.rawValue) }
            }
            // 默认全部启用
            return allCases
        }
    }

    // MARK: - 尺寸计算

    /// 实时字幕是否正在产出一行可见文字。
    /// 只有真的有字可显示时才算「在用」，否则空行会把药丸撑大却不显示内容。
    private var captionLineActive: Bool {
        showLiveCaptions && captionManager.isRunning && !captionManager.line.isEmpty
    }

    /// 需要「带歌词」那套更宽的收起尺寸：歌词或实时字幕任一在用。
    private var needsWideTicker: Bool {
        (showLyrics && tickerContent == .media) || captionLineActive
    }

    /// 收起高度：开启歌词或实时字幕时使用带歌词的高度，否则使用默认高度
    private var collapsedShapeHeight: CGFloat {
        if tickerContent.isPlugin {
            return max(IslandSizeCalculator.defaultCollapsedShapeHeight, IslandSizeCalculator.collapsedShapeHeight)
        }
        return needsWideTicker
            ? IslandSizeCalculator.collapsedShapeHeightWithLyrics
            : IslandSizeCalculator.collapsedShapeHeight
    }

    /// Ticker 行高度
    private let tickerLineHeight: CGFloat = 18

    private var tickerContent: IslandTickerContent {
        let media = captionLineActive || ((mediaManager.isPlaying || mediaManager.isWaitingForPreferredSource)
            && (showTickerLine || showLyrics))
        return .resolve(expanded: isExpanded, mediaTicker: media,
                        activityVisible: activityCoordinator.current != nil, pinned: pluginStore.library.pinned)
    }

    private var showTicker: Bool { tickerContent != .none }

    private var panelRefreshEnabled: Bool {
        isWindowVisible && handoffContentVisible && !expandPending && !collapseAnimating
            && notchWindow?.activityState.canRefreshPlugins == true
    }

    private var collapsedMediaMotion: CollapsedMediaMotion {
        CollapsedMediaMotion(canAnimate: panelRefreshEnabled && !isExpanded && !showContent && !shouldReduceMotion,
                             isPlaying: mediaManager.isPlaying && !mediaManager.currentTitle.isEmpty,
                             waitingForSource: mediaManager.isWaitingForPreferredSource,
                             captionVisible: captionLineActive, captionFresh: captionManager.lineIsFresh,
                             captionPaused: captionManager.isPlaybackPaused)
    }

    /// 收起状态总高度（含 Ticker）
    private var collapsedTotalHeight: CGFloat {
        collapsedShapeHeight + (showTicker ? tickerLineHeight + 4 : 0)
    }

    private var isReadyForLinkedPreview: Bool {
        state == .collapsed && !expandPending && !collapseAnimating
    }

    private func updateLinkedPreviewReadiness() {
        notchWindow?.isCollapsedPreviewReady = isReadyForLinkedPreview
    }

    private var isExpanded: Bool { state == .expanded }

    private var effectivePanelWidth: CGFloat { panelWidth(for: selectedWidget) }

    private func panelWidth(for widget: WidgetType?) -> CGFloat {
        let widgetCount = ExpandedPanelLayout.overviewWidgetCount(primaryWidgetCount: enabledWidgets.count,
            configuration: enabledWidgetsOverride == nil ? panelLayoutStore.configuration : nil)
        return ExpandedPanelLayout.width(preferred: panelWidth, available: availablePanelSize.width,
            automaticallyFit: panelAutoSize, widgetCount: widgetCount, selectedWidget: widget)
    }

    private var expandedWidth: CGFloat {
        isExpanded ? effectivePanelWidth : 0
    }

    private var naturalExpandedHeight: CGFloat {
        if isEditingPanelLayout, let editingViewportHeight {
            return min(availablePanelSize.height, editingViewportHeight)
        }
        let measurement = expandedMeasurement.flatMap {
            $0.matches(width: effectivePanelWidth, selectedWidget: selectedWidget, enabledWidgets: enabledWidgets, layoutSignature: panelMeasurementSignature) ? $0.height : nil
        }
        return ExpandedPanelLayout.height(
            measuredContentHeight: measurement ?? lastMeasuredPanelHeight ?? initialOverviewHeight,
            maximumHeight: ExpandedPanelLayout.maximumHeight(
                availableHeight: availablePanelSize.height,
                automaticallyFit: PanelHeightMode.resolved(storedValue: panelHeightMode,
                    legacyAutomaticallyFit: panelAutoSize) == .automatic,
                manualMaxHeight: panelBaseHeight
            )
        )
    }

    private var initialOverviewHeight: CGFloat? {
        guard selectedWidget == nil, panelLayoutStore.loadError == nil else { return nil }
        let automaticallyFit = PanelHeightMode.fitsDefaultContent(storedValue: panelHeightMode, legacyAutomaticallyFit: panelAutoSize)
        let base = ExpandedPanelLayout.initialOverviewHeight(configuration: panelLayoutStore.configuration,
            width: effectivePanelWidth, fitsContent: panelLayoutStore.shouldFitDefaultContent(automaticallyFit: automaticallyFit))
        let count = pluginStore.library.overview.count
        guard count > 0 else { return base }
        let strip = PanelPluginStrip.height(count: count, width: effectivePanelWidth - 2 * ExpandedPanelLayout.outerPadding)
        if panelLayoutStore.configuration.visibleItems.isEmpty {
            return ExpandedPanelLayout.headerHeight + 2 * ExpandedPanelLayout.outerPadding + strip
        }
        return base + strip + ExpandedPanelLayout.columnSpacing
    }

    private var expandedHeight: CGFloat {
        isExpanded ? naturalExpandedHeight : collapsedShapeHeight
    }

    private var contentWidth: CGFloat {
        isExpanded ? expandedWidth : pillWidth
    }

    private var contentHeight: CGFloat {
        isExpanded ? expandedHeight : collapsedTotalHeight
    }

    private var shapeWidth: CGFloat {
        isExpanded ? expandedWidth : pillWidth
    }

    private var displayedShapeWidth: CGFloat {
        if isExpanded, let transition = cardMorph.transition { return transition.displayedSize.width }
        return shapeWidth
    }

    // 收展时正文始终按面板宽度准备；只有媒体换页才跟随外壳的插值宽度。
    private var panelDisplayWidth: CGFloat { isExpanded ? displayedShapeWidth : effectivePanelWidth }

    private var shapeHeight: CGFloat {
        if isExpanded, let transition = cardMorph.transition { return transition.displayedSize.height }
        return isExpanded ? expandedHeight : collapsedTotalHeight
    }

    private var pillWidth: CGFloat {
        if tickerContent.isPlugin {
            // 仅在常驻摘要可见时保留 112 pt 文字和两侧各 12 pt 边距，不改写个人尺寸。
            return max(136, IslandSizeCalculator.collapsedPillWidth)
        }
        return needsWideTicker
            ? IslandSizeCalculator.collapsedPillWidthWithLyrics
            : IslandSizeCalculator.pillWidth(
                islandObscuredByNotch: islandObscuredByNotch,
                visibleSessionCount: 0
            )
    }

    /// 灵动岛外轮廓。背景填充与描边共用同一形状，避免两处参数漂移。
    private var islandShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: notchTopCornerRadius,
            bottomLeadingRadius: notchBottomCornerRadius,
            bottomTrailingRadius: notchBottomCornerRadius,
            topTrailingRadius: notchTopCornerRadius,
            style: .continuous
        )
    }

    private var pillStrokeOpacity: CGFloat { IslandStyle.strokeOpacity(for: colorScheme) }

    private var switchBackgroundFill: NSColor {
        IslandBackgroundPolicy.isDark(style: IslandBackgroundStyle.resolved(from: switchBackgroundStyle),
            applicationIsDark: colorScheme == .dark) ? .black : NSColor(white: 0.965, alpha: 1)
    }

    private var notchShapeOpenProgress: CGFloat {
        IslandSizeCalculator.openProgress(
            shapeHeight: shapeHeight,
            cachedExpandedShapeHeight: cachedExpandedShapeHeight
        )
    }

    private var notchTopCornerRadius: CGFloat {
        IslandSizeCalculator.topCornerRadius(for: state)
    }

    private var notchBottomCornerRadius: CGFloat {
        IslandSizeCalculator.bottomCornerRadius(openProgress: notchShapeOpenProgress)
    }

    // MARK: - 动画

    /// 展开与收起用不同弹簧：展开保留回弹，收起近乎不过冲。参数随屏幕尺寸分档，
    /// 见 IslandMotion。
    private var expandSpring: Animation { motionPreset.expand.animation }
    private var collapseSpring: Animation { motionPreset.collapse.animation }
    private static let contentFade = Animation.easeInOut(duration: IslandTokens.Duration.standard)
    /// Ticker 文本切换的淡入淡出动画：歌词行变化时不硬切
    private static let tickerTextTransition = Animation.easeInOut(duration: IslandTokens.Duration.text)
    /// 收起看门狗在动画时长之外额外等待的余量
    private static let collapseWatchdogSlack: TimeInterval = 0.25

    // MARK: - 主视图

    var body: some View {
        Group {
            if expandedContentOnly { expandedContent }
            else { islandBody }
        }
    }

    private var islandLayout: some View {
        let motion = collapsedMediaMotion
        return ZStack(alignment: .top) {
            // 背景形状：macOS 26 走玻璃材质，低版本回退纯色填充
            IslandSwitchBackground(topRadius: notchTopCornerRadius, bottomRadius: notchBottomCornerRadius,
                fillColor: switchBackgroundFill,
                allowsMorph: IslandBackgroundStyle.resolved(from: switchBackgroundStyle) != .glass,
                shadowOpacity: IslandStyle.shadowOpacity(for: colorScheme) + 0.02 * notchShapeOpenProgress,
                shadowRadius: 10 + 10 * notchShapeOpenProgress, shadowOffsetY: 3 + notchShapeOpenProgress,
                strokeOpacity: pillStrokeOpacity + (isHoveringPill ? 0.15 : 0)) { style in
                let shape = UnevenRoundedRectangle(topLeadingRadius: style.topRadius,
                    bottomLeadingRadius: style.bottomRadius, bottomTrailingRadius: style.bottomRadius,
                    topTrailingRadius: style.topRadius, style: .continuous)
                shape
                .fill(Color.clear)
                .background {
                    IslandGlassBackground(shape: shape, scheme: colorScheme, isExpanded: isExpanded)
                }
                .shadow(
                    color: IslandStyle.shadowColor(for: colorScheme)
                        .opacity(style.shadowOpacity),
                    radius: style.shadowRadius,
                    y: style.shadowOffsetY
                )
                .overlay {
                    shape.strokeBorder(
                        IslandStyle.strokeColor(for: colorScheme)
                            .opacity(style.strokeOpacity),
                        lineWidth: 0.5
                    )
                }
            }
            // 弹簧在外层 SwiftUI 插值，避免跨原生宿主更新时直接跳到终值。
            .scaleEffect(
                x: jellyTrigger ? (jellySettled ? jellyScale.xSettle : jellyScale.xPop) : 1.0,
                y: jellyTrigger ? (jellySettled ? jellyScale.ySettle : jellyScale.yPop) : 1.0
            )
            .frame(width: displayedShapeWidth, height: shapeHeight)
            .animation(cardMorph.transition == nil ? panelShapeAnimation : nil, value: selectedWidget)

            if isExpanded || collapseAnimating {
                expandedContent
                .frame(width: panelDisplayWidth, height: isExpanded ? shapeHeight : 0, alignment: .top)
                .clipped()
                .expandedPanelDebugFrame(id: "expandedPanelViewport")
                .opacity(showContent ? 1 : 0)
                .transition(.opacity)
                .allowsHitTesting(showContent)
                .zIndex(1)
            }

            // 收起状态内容
            ZStack(alignment: .top) {
                CollapsedPillView(
                    isExpanded: isExpanded,
                    isPlaying: motion.animateIndicator,
                    albumArt: mediaManager.currentArtwork,
                    albumArtData: mediaManager.currentArtworkData,
                    sourceIcon: mediaManager.sourceIcon,
                    artworkVersion: mediaManager.artworkVersion,
                    gifData: cachedGifData,
                    containerWidth: shapeWidth,
                    containerHeight: collapsedShapeHeight,
                    onTap: { expand(to: .expanded, from: .pointer) },
                    onFileDrop: focusResources.handleFileDrop,
                    activitySummary: activityCoordinator.current?.title
                )
                .gesture(
                    DragGesture(minimumDistance: 15, coordinateSpace: .global)
                        .onEnded { value in
                            // 下滑展开
                            let dy = value.translation.height
                            if dy > 15 && !isExpanded {
                                expand(to: .expanded, from: .pointer)
                            }
                        }
                )
                .offset(magneticOffset)
                .frame(width: shapeWidth, height: collapsedShapeHeight)

                // Ticker 行
                if case .plugin(let entry) = tickerContent {
                    Button { openPluginCenter(detail: entry.id) } label: {
                        PinnedPluginLine(entry: entry, active: panelRefreshEnabled)
                            .frame(width: max(1, shapeWidth - 24), height: tickerLineHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.localized(zh: "打开作品详情", en: "Open work details"))
                    .expandedPanelDebugFrame(id: "pluginLineButton")
                    .offset(y: collapsedShapeHeight + 2)
                } else if showTicker {
                    MarqueeText(
                        text: tickerText,
                        font: .system(size: 10, weight: .medium),
                        availableWidth: shapeWidth - 28,
                        speed: tickerSpeed,
                        isAnimated: motion.scrollTicker
                    )
                    .foregroundColor(IslandStyle.tertiaryText(for: colorScheme))
                    .frame(width: shapeWidth, height: tickerLineHeight)
                    .offset(y: collapsedShapeHeight - 8)
                    // 不要用 .id(tickerText) 做转场：那会让每次歌词换行都销毁重建
                    // MarqueeText，其 @State textWidth 归零后要等一轮 preference
                    // 测量才恢复，反而在换行瞬间抖一下；且 0.25s 过渡期内新旧两个
                    // TimelineView(.animation) 会同时逐帧渲染。
                    // 滚动位置的重置由 MarqueeText 自身的 onChange(of: text) 负责。
                    .animation(shouldReduceMotion ? nil : Self.tickerTextTransition, value: tickerText)
                }
            }
            .frame(width: shapeWidth, height: collapsedTotalHeight, alignment: tickerContent.isPlugin ? .top : .center)
            .expandedPanelDebugFrame(id: "collapsedPillBounds")
            .opacity(showContent || !handoffContentVisible ? 0 : 1)
            .allowsHitTesting(!showContent)
            .zIndex(0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .contextMenu {
            if taskInbox != nil {
                Button(L10n.quickCapture, action: openQuickCapture)
                    .disabled(!canOpenQuickAction)
            }
            Button(L10n.pluginMarket) { openPluginCenter() }
                .disabled(!canOpenQuickAction)
            Button(L10n.preferences) {
                openSettingsWindow()
            }
            Divider()
            Button(L10n.quit) {
                NSApp.terminate(nil)
            }
        }
        .preferredColorScheme(colorScheme)
    }

    private var isChoosingAction: Bool { focusResources.fileDrop != nil || quickCapture.isPresented || pluginSession != nil }
    private var canOpenQuickAction: Bool { !isChoosingAction && !isEditingPanelLayout && !isTaskLinksPresented }

    private func openPluginCenter(detail: PanelPluginWorkID? = nil) {
        guard canOpenQuickAction else { return }
        if !isExpanded { expand(to: .expanded, from: .pointer) }
        let session = PanelPluginSession()
        if let detail { session.openInstalledDetail(detail, in: pluginStore.library) }
        pluginSession = session
    }

    private func openQuickCapture() {
        guard taskInbox != nil, canOpenQuickAction else { return }
        if !isExpanded { expand(to: .expanded, from: .pointer) }
        quickCapture.isPresented = true
    }

    private func dismissQuickAction() {
        focusResources.cancelFileDrop()
        quickCapture.isPresented = false
        pluginSession = nil
    }

    private var islandWithQuickActions: some View {
        islandLayout
            .popover(isPresented: Binding<Bool>(
                get: { isExpanded && showContent && isChoosingAction },
                set: { if !$0 { dismissQuickAction() } }
            ), arrowEdge: .bottom) {
                if focusResources.fileDrop != nil {
                    FileDropChoiceView(resources: focusResources)
                } else if quickCapture.isPresented, let taskInbox {
                    QuickCaptureView(capture: quickCapture, inbox: taskInbox, resources: focusResources)
                } else if let pluginSession {
                    StandalonePluginCenter(store: pluginStore, session: pluginSession) { self.pluginSession = nil }
                }
            }
            .onChange(of: isChoosingAction) { _, presented in
                if presented { cancelExpandedAutoHide() }
                else if isExpanded { scheduleExpandedAutoHide() }
                activityCoordinator.refreshPresentation()
            }
    }

    private var islandPresentationBody: some View {
        islandWithQuickActions
        .onChange(of: isReadyForLinkedPreview, initial: true) { _, _ in
            updateLinkedPreviewReadiness()
        }
        .onChange(of: showContent) { _, visible in
            if !visible, cardMorph.transition != nil { cardMorph.transition = nil }
        }
        .onChange(of: expandedHeight) { oldHeight, newHeight in
            guard isExpanded else { return }
            if newHeight < oldHeight - 0.5 {
                // 换页后内容变矮：窗口先留在旧尺寸，否则形状动画会被窗口裁掉一截。
                holdPanelWindowSizeForShrink(from: CGSize(width: effectivePanelWidth, height: oldHeight))
            }
            cachedExpandedShapeHeight = max(collapsedShapeHeight + 1, newHeight)
            scheduleExpandedWindowResize()
        }
        .onChange(of: effectivePanelWidth) { oldWidth, newWidth in
            if newWidth < oldWidth - 0.5 {
                holdPanelWindowSizeForShrink(from: CGSize(width: oldWidth, height: naturalExpandedHeight))
            }
            reconcileExpandedMeasurement()
            scheduleExpandedWindowResize()
        }
        .onChange(of: panelMeasurementSignature) { _, _ in
            if let selectedWidget, !enabledWidgets.contains(selectedWidget) { self.selectedWidget = nil }
            reconcileExpandedMeasurement()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookEditPanelLayout)) { _ in
            guard !notesManager.isEditing || notesManager.closeEditor() else { return }
            selectedWidget = nil
            expand(to: .expanded)
            layoutEditRequest += 1
        }
        .onChange(of: selectedWidget) { _, newWidget in
            if newWidget != .notes, notesManager.isEditing {
                if !notesManager.closeEditor() { selectedWidget = .notes }
            }
            reconcileExpandedMeasurement()
        }
        .onChange(of: notesManager.isEditing) { _, editing in
            if editing { selectedWidget = .notes }
        }
        .onChange(of: shouldReduceMotion) { _, enabled in
            if enabled {
                resetHoverEffects()
                handoffContentVisible = true
            }
        }
        .onChange(of: state) { _, newState in
            if newState == .collapsed {
                dismissQuickAction()
                cancelExpandedAutoHide()
            } else {
                scheduleExpandedAutoHide()
            }
        }
        .onChange(of: expandedInactivityAutoHideDelay) { _, _ in
            scheduleExpandedAutoHide()
        }
        .onChange(of: tickerContent) { _, newValue in
            guard !isExpanded, !collapseAnimating else { return }
            // 入站准备已经按当前播放状态同步尺寸，不能再排入旧 ticker 收缩任务。
            guard notchWindow?.handoffState.pendingPreparation == nil else { return }
            if notchWindow?.isHandoffLayoutLocked == true {
                handoffResizePending = true
                return
            }
            let generation = collapseGeneration
            if newValue != .none {
                // Ticker 出现：先调大窗口，再让 SwiftUI 动画渲染
                resizeCollapsedWindow()
            } else {
                // Ticker 消失：先动画收缩，再缩小窗口
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    guard generation == self.collapseGeneration,
                          self.state == .collapsed, !self.showTicker else { return }
                    resizeCollapsedWindow()
                }
            }
        }
        .onChange(of: showLiveCaptions) { _, enabled in
            applyCaptionPreference(enabled)
        }
        .onChange(of: mediaManager.elapsedTime) { _, elapsed in
            // 时间轴对齐只为让媒体时间来源（歌词）与捕获时钟同基准；
            // 对齐自带节流与跳变保护，20 Hz 调用不会造成反复重锚。
            guard showLiveCaptions, captionManager.isRunning else { return }
            captionManager.syncPlayback(
                position: elapsed,
                rate: mediaManager.playbackRate,
                signature: "\(mediaManager.currentTitle)|\(mediaManager.currentArtist)|\(Int(mediaManager.duration))"
            )
        }
        .onChange(of: mediaManager.currentTitle) { _, _ in
            // 换源后重新信任播放器位置，避免被上一首歌的抖动永久降级。
            captionManager.resetTimelinePreference()
        }
        .onChange(of: mediaManager.isPlaying) { _, playing in
            // 播放/暂停都重新结算一次歌词：暂停时清空，恢复时按当前曲目重灌。
            guard showLiveCaptions, captionManager.isRunning else { return }
            // 暂停还要冻结字幕时间轴：`elapsedTime` 停更之后就不会再有对齐调用，
            // 只靠 `syncPlayback` 拦不住，时钟会按最后一次的速率继续外推。
            captionManager.setPlaybackPaused(!playing, position: mediaManager.elapsedTime)
            pushLyricsToCaption()
        }
        .onChange(of: captionManager.isRunning) { _, running in
            // 暂停状态下才打开字幕：启动完成时补一次冻结，否则同样会自己往下走。
            guard running, showLiveCaptions else { return }
            captionManager.setPlaybackPaused(!mediaManager.isPlaying, position: mediaManager.elapsedTime)
        }
        .onChange(of: mediaManager.lyricsManager.stateVersion) { _, _ in
            pushLyricsToCaption()
        }
    }

    private var islandActivityBody: some View {
        islandPresentationBody
        .onChange(of: activityNotificationsEnabled) { _, enabled in
            activityCoordinator.setEnabled(enabled)
            deadlineMonitor?.refresh()
        }
        .onChange(of: focusSessionManager.activeSession) { _, _ in deadlineMonitor?.refresh() }
        .onChange(of: focusSessionManager.storageError) { _, _ in deadlineMonitor?.refresh() }
        .onChange(of: calendarManager.isRequestingAccess) { _, _ in activityCoordinator.refreshPresentation() }
        .onChange(of: notchWindow?.activityState.isActive) { _, active in
            if active == true { startHoverPolling() }
            else { stopHoverPolling(); resetHoverEffects(); cancelExpandedAutoHide() }
            activityCoordinator.refreshPresentation()
        }
        .onChange(of: notesManager.isEditing) { _, _ in activityCoordinator.refreshPresentation() }
        .onChange(of: isPanelInteractionActive) { _, _ in
            activityCoordinator.refreshPresentation()
            if isExpanded { scheduleExpandedAutoHide() }
        }
        .onChange(of: isTaskLinksPresented) { _, _ in activityCoordinator.refreshPresentation() }
        .onChange(of: isEditingPanelLayout) { _, _ in activityCoordinator.refreshPresentation() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            stopHoverPolling()
            cancelExpandedAutoHide()
            resetHoverEffects()
            notchWindow?.activityState.setSystemAwake(false)
            activityCoordinator.refreshPresentation()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            startHoverPolling()
            deadlineMonitor?.resynchronize()
            activityCoordinator.refreshPresentation()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            deadlineMonitor?.resynchronize()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name.NSSystemClockDidChange)) { _ in
            deadlineMonitor?.resynchronize()
        }
        .onChange(of: notchWindow != nil) { _, _ in updateLinkedPreviewReadiness() }
        .onAppear(perform: handleAppearance)
        .task { await taskInbox?.prepare() }
    }

    private var islandBody: some View {
        islandActivityBody
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notification in
            guard let window = notification.object as? NotchWindow,
                  window === resolveNotchWindow() else { return }
            isWindowVisible = window.isVisible && window.occlusionState.contains(.visible)
            if isWindowVisible {
                restoreCancelledHandoffContentIfNeeded(window: window)
            } else {
                resetHoverEffects()
            }
            activityCoordinator.refreshPresentation()
            scheduleExpandedAutoHide()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookDidFinishInteractivePreview)) { notification in
            guard let window = notchWindow, notification.object as AnyObject? === window else { return }
            flushHandoffWindowResize()
            startHoverPolling()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookScrollDown)) { _ in
            // 窗口层已过滤同一次手势的尾帧。面板收好后允许下一次独立下滑。
            guard !isExpanded, !collapseAnimating else { return }
            expand(to: .expanded, from: .scroll)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookRevealPanel)) { notification in
            guard let window = resolveNotchWindow(), notification.object as AnyObject? === window else { return }
            consumePanelReveal(on: window)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookCollapse)) { _ in
            // 切换到另一个岛时必须收起，即使在编辑网页链接。
            collapse(force: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookWindowDidPresent)) { notification in
            guard let window = notchWindow, notification.object as AnyObject? === window else { return }
            flushHandoffWindowResize()
            restoreCancelledHandoffContentIfNeeded(window: window)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookHandoffLayoutDidUnlock)) { notification in
            guard let window = notchWindow, notification.object as AnyObject? === window else { return }
            flushHandoffWindowResize()
            restoreCancelledHandoffContentIfNeeded(window: window)
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            if let notchWindow { AppDelegate.shared?.updateWindowAppearance(notchWindow) }
            panelLayoutStore.reload()
            pluginStore.reload()
            activityCoordinator.refreshPresentation()
            deadlineMonitor?.refresh()
            // UserDefaults 变更时更新窗口大小
            if state == .collapsed {
                resizeCollapsedWindow()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("GifDidChange"))) { _ in
            // 仅在 GIF 选择变更时重新加载
            loadGifData()
        }
        .onReceive(NotificationCenter.default.publisher(for: .xnookLicenseLocked)) { _ in
            mediaManager.stopMonitoring()
            calendarManager.stopMonitoring()
            deadlineMonitor?.suspend()
            notesManager.flushPendingChanges()
            stopHoverPolling()
            cancelExpandedAutoHide()
        }
        .onDisappear {
            dismissQuickAction()
            collapseGeneration += 1
            expandPending = false
            collapseAnimating = false
            stopHoverPolling()
            cancelExpandedAutoHide()
            resetHoverEffects()
            if AppDelegate.shared?.discardsPendingNotesOnTermination != true { notesManager.flushPendingChanges() }
            deadlineMonitor?.suspend()
            activityCoordinator.configurePresentation { false }
            isWindowVisible = false
            notchWindow?.keyEquivalentHandler = nil
            notchWindow?.removeHandoffPreparationHandler()
            if let observer = terminateObserver {
                NotificationCenter.default.removeObserver(observer)
                terminateObserver = nil
            }
        }
    }

    // MARK: - 展开/收起逻辑（与 X Island 完全一致）

    private func installHandoffHandler(on window: NotchWindow) {
        window.installHandoffPreparationHandler { [weak window] generation in
            guard let window else { return }
            prepareCollapsedForHandoff(window: window, generation: generation)
        }
    }

    /// 切换接管必须原子收起，普通 collapse 的弹簧与延迟缩窗不能参与入站。
    private func prepareCollapsedForHandoff(window: NotchWindow, generation: UInt64) {
        guard window.handoffState.pendingPreparation == generation,
              preparedHandoffGeneration != generation else { return }
        preparedHandoffGeneration = generation
        handoffResizePending = false
        let hasDirectionalMotion = window.inboundSwitchMotion != nil
        notesManager.flushPendingChanges()
        cancelExpandedAutoHide()
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            collapseGeneration += 1
            expandPending = false
            collapseAnimating = false
            expandedByHover = false
            expandedResizeScheduled = false
            expandedMeasurement = nil
            selectedWidget = nil
            isTaskLinksPresented = false
            isPanelInteractionActive = false
            showContent = false
            state = .collapsed
            lastCollapseAt = Date()
            resetHoverEffects()
            previousMouseY = NSEvent.mouseLocation.y
            handoffContentVisible = shouldReduceMotion || hasDirectionalMotion
            window.islandState = .collapsed
            window.resizeToFitCollapse(contentWidth: pillWidth, contentHeight: collapsedTotalHeight)
        }
        // 下一轮布局先提交无动画胶囊，再显示底壳；旧请求不能显示或淡入新一代内容。
        DispatchQueue.main.async {
            guard preparedHandoffGeneration == generation else { return }
            guard window.completeInboundHandoffPreparation(generation: generation) else {
                restoreCancelledHandoffContentIfNeeded(window: window)
                return
            }
            let duration = IslandHandoffState.inboundContentDuration(
                reduceMotion: shouldReduceMotion || hasDirectionalMotion
            )
            if duration == 0 {
                handoffContentVisible = true
            } else {
                withAnimation(.easeOut(duration: duration)) { handoffContentVisible = true }
            }
        }
    }

    private func restoreCancelledHandoffContentIfNeeded(window: NotchWindow) {
        guard !handoffContentVisible, let generation = preparedHandoffGeneration,
              window.canRestoreHandoffContent(after: generation) else { return }
        handoffContentVisible = true
    }

    private enum ExpansionTrigger {
        case automatic
        case pointer
        case scroll
    }

    private func expand(to newState: IslandState, from trigger: ExpansionTrigger = .automatic) {
        guard !expandPending, notchWindow?.isSwitchingApps != true else { return }
        let directInteraction = trigger != .automatic
        let timing = directInteraction ? notchWindow?.expansionTiming : nil
        if trigger == .pointer { timing?.beginPointerExpansion() }
        notchWindow?.isCollapsedPreviewReady = false
        collapseGeneration += 1
        let generation = collapseGeneration
        collapseAnimating = false
        expandPending = true
        expandedAt = Date()
        calendarRecenterTrigger += 1

        // 同步状态到窗口层
        if let window = notchWindow {
            window.islandState = newState
            if !expandedByHover, trigger != .scroll { window.makeKey() }
        }

        // 展开时恢复光标和果冻状态
        if isHoveringPill {
            isHoveringPill = false
            jellyTrigger = false
            jellySettled = false
            jellyGeneration += 1
            Self.invisibleCursor.pop()
        }

        let target = targetSize(for: newState)
        if case .expanded = newState {
            cachedExpandedShapeHeight = naturalExpandedHeight
        }

        let rebaseCollapsedLayout = directInteraction && !shouldReduceMotion && !isExpanded
        // 先确定原生窗口的几何，首帧交给动画事务渲染。
        onSizeChange?(target.width, target.height, !directInteraction)
        if rebaseCollapsedLayout {
            // 扩窗改变了局部坐标原点。先用新宽度居中排好收起态，再启动外壳动画。
            notchWindow?.contentView?.layoutSubtreeIfNeeded()
        }

        let runExpansion = { [motionPreset] in
            if self.shouldReduceMotion {
                timing?.animationStarting(in: notchWindow?.contentView, reduceMotion: true)
                self.state = newState
                self.showContent = true
            } else {
                // 2. 形状弹簧动画
                let expandMotion = directInteraction ? IslandMotion.directExpansion : motionPreset.expand
                timing?.animationStarting(in: notchWindow?.contentView, reduceMotion: false)
                withAnimation(expandMotion.animation) {
                    self.state = newState
                }
                let contentMotion = directInteraction
                    ? Animation.easeOut(duration: IslandMotion.directExpansionContentDuration)
                    : Self.contentFade.delay(0.04)
                withAnimation(contentMotion) {
                    self.showContent = true
                }
            }
            self.expandPending = false
        }

        if directInteraction {
            guard generation == collapseGeneration, expandPending else { return }
            runExpansion()
            if trigger == .scroll, !expandedByHover, let window = notchWindow, !window.isKeyWindow {
                // 先提交下滑动画。键盘焦点不阻塞展开，收起或交接后也不能再夺回焦点。
                DispatchQueue.main.async { [weak window] in
                    guard let window, notchWindow === window, generation == collapseGeneration,
                          isExpanded, window.islandState == .expanded, window.isVisible,
                          !NSApp.isHidden, !window.isHiddenByUser, !window.isHiddenByIslandSwitch,
                          !window.isSwitchingApps else { return }
                    window.makeKey()
                }
            }
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
            guard generation == self.collapseGeneration, self.expandPending else { return }
            runExpansion()
        }
    }

    /// 链接面板打开时只允许强制收起（例如切换应用），避免自动收起丢掉正在编辑的内容。
    static func allowsCollapse(isTaskLinksPresented: Bool, forced: Bool) -> Bool {
        forced || !isTaskLinksPresented
    }

    private func collapse(force: Bool = false) {
        if notchWindow?.isInteractiveSwitchPreviewActive == true {
            notchWindow?.cancelIslandSwitchPreview()
            return
        }
        guard !isEditingPanelLayout || force else { return }
        guard !isChoosingAction || force else { return }
        guard Self.allowsCollapse(isTaskLinksPresented: isTaskLinksPresented, forced: force) else { return }
        notchWindow?.expansionTiming?.cancel()
        notchWindow?.isCollapsedPreviewReady = false
        expandPending = false
        expandedByHover = false
        cancelExpandedAutoHide()
        notesManager.flushPendingChanges()
        collapseGeneration += 1
        let generation = collapseGeneration
        lastCollapseAt = Date()
        collapseAnimating = true

        // 收起时恢复光标和果冻状态
        if isHoveringPill {
            isHoveringPill = false
            jellyTrigger = false
            jellySettled = false
            jellyGeneration += 1
            Self.invisibleCursor.pop()
        }

        // 1. 形状动画收起
        if shouldReduceMotion {
            showContent = false
            state = .collapsed
        } else {
            withAnimation(motionPreset.collapse.animation) {
                showContent = false
                state = .collapsed
            }
        }

        // 2. 形状动画结束后调整窗口大小。
        // 收尾做成幂等，并由正常回调与看门狗两条路径调用：正常回调会因 generation
        // 过期被吞掉（收起期间视图消失、屏幕切换等），那样 collapseAnimating 会永久
        // 停在 true，此后轮询恒把指针判为在面板外，悬停展开彻底失效且只能重启。
        let settleDelay = shouldReduceMotion ? 0 : IslandMotion.settleDuration(for: motionPreset.collapse)
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [self] in
            completeCollapse(generation: generation)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay + Self.collapseWatchdogSlack) { [self] in
            completeCollapse(generation: generation)
        }
    }

    /// 收起收尾：把窗口收缩到胶囊尺寸并解除 collapseAnimating。幂等，可安全重复调用。
    private func completeCollapse(generation: Int) {
        // generation 已过期说明有更新的展开或收起接管，交给它收尾。
        guard generation == collapseGeneration, collapseAnimating, state == .collapsed else { return }
        let w = pillWidth
        let h = collapsedTotalHeight
        DispatchQueue.main.async { [self] in
            guard generation == collapseGeneration, collapseAnimating, state == .collapsed else { return }
            if let window = notchWindow {
                window.resizeToFitCollapse(contentWidth: w, contentHeight: h)
                window.islandState = state
            }
            collapseAnimating = false
            NotificationCenter.default.post(name: .islandDidCollapse, object: nil)
        }
    }

    private func targetSize(for state: IslandState) -> (width: CGFloat, height: CGFloat) {
        state == .expanded
            ? panelWindowSize
            : (pillWidth, collapsedTotalHeight)
    }

    /// 传给窗口的面板尺寸。换页缩小动画期间取「当前尺寸 ∪ 保留尺寸」的较大值，
    /// 让形状有地方做完动画，动画收尾后再真正收缩窗口。
    private var panelWindowSize: (width: CGFloat, height: CGFloat) {
        var width = effectivePanelWidth
        var height = naturalExpandedHeight
        if let transition = cardMorph.transition {
            width = max(width, transition.windowSize.width)
            height = max(height, transition.windowSize.height)
        }
        if let hold = panelResizeHold {
            width = max(width, hold.width)
            height = max(height, hold.height)
        }
        return (width, height)
    }

    /// 面板即将缩小：先把窗口保留在旧尺寸，动画结束后再缩。
    private func holdPanelWindowSizeForShrink(from size: CGSize) {
        guard !shouldReduceMotion, isExpanded else { return }
        // 非有限值一律当 0：一旦把 NaN 存进来，max() 会一直返回 NaN，窗口就再也缩不回去。
        let incoming = CGSize(width: size.width.isFinite ? size.width : 0,
                              height: size.height.isFinite ? size.height : 0)
        let current = panelResizeHold ?? .zero
        panelResizeHold = CGSize(width: max(current.width, incoming.width),
                                 height: max(current.height, incoming.height))
        panelResizeHoldToken += 1
        let token = panelResizeHoldToken
        let delay = IslandMotion.settleDuration(for: IslandMotion.panelSwitch) + 0.06
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard token == panelResizeHoldToken else { return }
            panelResizeHold = nil
            if isExpanded { scheduleExpandedWindowResize() }
        }
    }

    private func resizeCollapsedWindow() {
        updateLinkedPreviewReadiness()
        if notchWindow?.isHandoffLayoutLocked == true {
            handoffResizePending = true
            return
        }
        if let window = notchWindow {
            window.resizeToFitCollapse(contentWidth: pillWidth, contentHeight: collapsedTotalHeight)
        } else {
            onSizeChange?(pillWidth, collapsedTotalHeight, true)
        }
    }

    private func scheduleExpandedWindowResize() {
        if isExpanded, notchWindow?.isHandoffLayoutLocked == true {
            handoffResizePending = true
            return
        }
        guard isExpanded, !expandedResizeScheduled else { return }
        expandedResizeScheduled = true
            // 宽度、偏好和实测高度可在同一轮更新，合并后使用最新值，避免窗口反馈重复布局。
        DispatchQueue.main.async {
            expandedResizeScheduled = false
            guard isExpanded else { return }
            if notchWindow?.isHandoffLayoutLocked == true {
                handoffResizePending = true
                return
            }
            let size = panelWindowSize
            onSizeChange?(size.width, size.height, false)
        }
    }

    private func flushHandoffWindowResize() {
        guard handoffResizePending, notchWindow?.isHandoffLayoutLocked != true,
              notchWindow?.handoffState.pendingPreparation == nil else { return }
        handoffResizePending = false
        if isExpanded { scheduleExpandedWindowResize() } else { resizeCollapsedWindow() }
    }

    // MARK: - 鼠标悬停检测

    /// 低频轮询间隔（鼠标远离时），仅检测进入/离开，大幅节省 CPU
    private static let hoverPollIntervalSlow: TimeInterval = 0.25
    /// 高频轮询间隔（鼠标靠近时），保证吸附和果冻动画流畅
    private static let hoverPollIntervalFast: TimeInterval = 0.016
    /// 自动收起的最小延迟；低于此值 ExpandedAutoHideController 不调度收起
    private static let minimumAutoHideDelay: TimeInterval = 0.1
    /// 鼠标接近判定距离（屏幕宽度的一定比例）
    private static let hoverProximityRange: CGFloat = 300

    static func shouldTriggerHoverJelly(
        isPointerInside: Bool,
        wasPointerInside: Bool,
        isExpanded: Bool,
        collapseAnimating: Bool,
        previousMouseY: CGFloat,
        currentMouseY: CGFloat,
        isHandoffSuppressed: Bool = false,
        isSwitchingApps: Bool = false
    ) -> Bool {
        isPointerInside
            && !isExpanded
            && !collapseAnimating
            && !isHandoffSuppressed
            && !isSwitchingApps
            && (!wasPointerInside || previousMouseY < currentMouseY)
    }

    static func shouldExpandForHover(
        isPointerInside: Bool,
        isExpanded: Bool,
        hasPassedCollapseCooldown: Bool,
        hoverToExpandPanel: Bool,
        isSwitchingApps: Bool,
        isHandoffSuppressed: Bool = false
    ) -> Bool {
        isPointerInside
            && !isExpanded
            && hasPassedCollapseCooldown
            && hoverToExpandPanel
            && !isSwitchingApps
            && !isHandoffSuppressed
    }

    static func hoverHitFrame(
        windowFrame: CGRect,
        screenFrame: CGRect?,
        isExpanded: Bool
    ) -> CGRect {
        var hitFrame = windowFrame

        if isExpanded {
            hitFrame = windowFrame.insetBy(dx: -20, dy: -20)
            if let screenFrame {
                let minX = max(hitFrame.minX, screenFrame.minX)
                let maxX = min(hitFrame.maxX, screenFrame.maxX)
                if maxX >= minX {
                    hitFrame.origin.x = minX
                    hitFrame.size.width = maxX - minX
                }
            }
            return hitFrame
        }

        if let screenFrame {
            let screenTop = screenFrame.maxY
            hitFrame.size.height += max(0, screenTop - hitFrame.maxY) + 1
        }
        return hitFrame
    }

    static func shouldDeferExpandedAutoHide(
        mouseLocation: CGPoint,
        windowFrame: CGRect,
        screenFrame: CGRect?
    ) -> Bool {
        hoverHitFrame(
            windowFrame: windowFrame,
            screenFrame: screenFrame,
            isExpanded: true
        ).contains(mouseLocation)
    }

    private func startHoverPolling() {
        stopHoverPolling()
        // 默认从低频开始，鼠标接近 notch 区域时自动加速
        hoverPollingFast = false
        scheduleHoverPoll(interval: Self.hoverPollIntervalSlow)
    }

    private func stopHoverPolling() {
        hoverPollGeneration &+= 1
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    /// 窗口隐藏后不再进入悬停分支，因此必须主动配对释放透明光标。
    private func resetHoverEffects() {
        guard isHoveringPill || jellyTrigger || jellySettled
                || magneticOffset != .zero || wasPointerInsidePillHitFrame else { return }
        if isHoveringPill {
            Self.invisibleCursor.pop()
            isHoveringPill = false
        }
        jellyGeneration += 1
        jellyTrigger = false
        jellySettled = false
        magneticOffset = .zero
        wasPointerInsidePillHitFrame = false
    }

    private func resolveNotchWindow() -> NotchWindow? {
        let host = NotchWindow.contentHost(owner: AppDelegate.shared?.notchWindow, cached: notchWindow,
                                           windows: NSApp.windows)
        if notchWindow !== host { notchWindow = host }
        return host
    }

    /// 调度单次轮询，完成后根据鼠标距离决定下次频率
    private func scheduleHoverPoll(interval: TimeInterval) {
        guard notchWindow?.activityState.isSystemAwake != false else { stopHoverPolling(); return }
        hoverTimer?.invalidate()
        hoverPollGeneration &+= 1
        let generation = hoverPollGeneration
        hoverTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { _ in
            guard generation == hoverPollGeneration else { return }
            pollMousePosition()
        }
    }

    /// 轮询后根据鼠标距离动态切换频率
    private func adjustHoverPollingSpeed(mouseNear: Bool) {
        let shouldFast = mouseNear || isHoveringPill || isExpanded
        if shouldFast != hoverPollingFast {
            hoverPollingFast = shouldFast
            // 当前 Timer 是 non-repeating，下次 pollMousePosition 末尾会用新间隔重新调度
        }
        let interval = hoverPollingFast ? Self.hoverPollIntervalFast : Self.hoverPollIntervalSlow
        scheduleHoverPoll(interval: interval)
    }

    private func pollMousePosition() {
        // 系统文件面板关闭没有统一的 SwiftUI 状态通知，复用现有轮询恢复等待中的提示。
        if activityCoordinator.current != nil || activityCoordinator.pendingCount > 0 {
            activityCoordinator.refreshPresentation()
        }
        guard let window = resolveNotchWindow() else {
            scheduleHoverPoll(interval: Self.hoverPollIntervalSlow)
            return
        }
        if window.isInteractiveSwitchPreviewActive {
            cancelExpandedAutoHide()
            scheduleHoverPoll(interval: Self.hoverPollIntervalSlow)
            return
        }
        let visible = window.isVisible && window.occlusionState.contains(.visible)
        let panelSize = window.maximumExpandedContentSize()
        if availablePanelSize != panelSize { availablePanelSize = panelSize }
        if isWindowVisible != visible { isWindowVisible = visible }
        if visible { restoreCancelledHandoffContentIfNeeded(window: window) }
        // 形变距离随屏幕变大，动效参数跟着档位走；窗口跨屏后需要换档。
        if let screenWidth = window.screen?.frame.width {
            let tier = IslandMotion.tier(forScreenWidth: screenWidth)
            if tier != motionTier { motionTier = tier }
        }
        guard visible else {
            window.cancelIslandSwitchPreview(animated: false)
            cancelExpandedAutoHide()
            resetHoverEffects()
            scheduleHoverPoll(interval: Self.hoverPollIntervalSlow)
            return
        }
        guard !window.isDragging else {
            scheduleHoverPoll(interval: Self.hoverPollIntervalFast)
            return
        }

        // 更新 notch 遮挡状态
        let obscured = window.isObscuredByPhysicalNotch()
        if obscured != islandObscuredByNotch {
            islandObscuredByNotch = obscured
        }

        let mouse = NSEvent.mouseLocation
        let hitFrame = Self.hoverHitFrame(
            windowFrame: window.frame,
            screenFrame: isExpanded ? window.screen?.visibleFrame : window.screen?.frame,
            isExpanded: isExpanded
        )

        let physicallyInside = hitFrame.contains(mouse)
        let handoffSuppressed = window.observeHandoffPointer(isInside: physicallyInside)
        let switching = window.isSwitchingApps || window.swipeRecognizer.consumesHorizontalScroll
        var inside = physicallyInside
        let wasInside = wasPointerInsidePillHitFrame

        if collapseAnimating { inside = false }

        // 检测鼠标从下方进入药丸（仅收起状态且无动画时）
        if !shouldReduceMotion && Self.shouldTriggerHoverJelly(
            isPointerInside: inside,
            wasPointerInside: wasInside,
            isExpanded: isExpanded,
            collapseAnimating: collapseAnimating,
            previousMouseY: previousMouseY,
            currentMouseY: mouse.y,
            isHandoffSuppressed: handoffSuppressed,
            isSwitchingApps: switching
        ) {
            if !isHoveringPill {
                isHoveringPill = true
                jellySettled = false
                jellyGeneration += 1  // 新一代动画，废弃旧的 asyncAfter
                let gen = jellyGeneration
                Self.invisibleCursor.push()
                // 果冻弹跳：先大幅弹起
                withAnimation(.spring(response: 0.5, dampingFraction: 0.3)) {
                    jellyTrigger = true
                }
                // 回弹到稍大状态（检查 generation，防止旧计时器干扰）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
                    guard gen == self.jellyGeneration else { return }
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.4)) {
                        self.jellySettled = true
                    }
                }
            }
        } else if !inside || isExpanded || collapseAnimating || handoffSuppressed || switching {
            if isHoveringPill {
                isHoveringPill = false
                jellyGeneration += 1  // 废弃所有进行中的果冻计时器
                Self.invisibleCursor.pop()
                withAnimation(.easeOut(duration: 0.2)) {
                    jellyTrigger = false
                    jellySettled = false
                }
            }
        }

        // @State 的 setter 不做值相等判别，写一次就使视图失效一次。本函数最快以 0.016s
        // 被调用，无条件写入会让展开后的面板持续全树重算，必须仅在值变化时写入。
        if previousMouseY != mouse.y { previousMouseY = mouse.y }
        if wasPointerInsidePillHitFrame != inside { wasPointerInsidePillHitFrame = inside }

        // 吸附效果：鼠标靠近药丸时水平偏移
        if !shouldReduceMotion, !isExpanded, !collapseAnimating,
           !handoffSuppressed, !switching {
            let pillCenterX = window.frame.midX
            let pillCenterY = window.frame.minY + collapsedShapeHeight / 2
            let dx = mouse.x - pillCenterX
            let dy = mouse.y - pillCenterY
            let distance = sqrt(dx * dx + dy * dy)

            if distance < Self.magneticRange, distance > 1 {
                let strength = 1.0 - distance / Self.magneticRange
                let offsetX = dx * strength * 0.15
                let clamped = max(-Self.magneticMaxOffset, min(Self.magneticMaxOffset, offsetX))
                let newOffset = CGSize(width: clamped, height: 0)
                // 仅在变化超过阈值时触发动画，避免每帧重启动画
                if abs(newOffset.width - magneticOffset.width) > 0.5 {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        magneticOffset = newOffset
                    }
                }
            } else if magneticOffset != .zero {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) {
                    magneticOffset = .zero
                }
            }
        } else if magneticOffset != .zero {
            magneticOffset = .zero
        }

        // 指针进入时取消等待；离开后仅启动一次，重复轮询保持原倒计时。
        scheduleExpandedAutoHide()

        if Self.shouldExpandForHover(
            isPointerInside: inside,
            isExpanded: isExpanded,
            hasPassedCollapseCooldown: Date().timeIntervalSince(lastCollapseAt) > 0.65,
            hoverToExpandPanel: hoverToExpandPanel,
            isSwitchingApps: switching,
            isHandoffSuppressed: handoffSuppressed
        ) {
            expandedByHover = true
            expandedAt = Date()
            expand(to: .expanded)
        } else if !inside && isExpanded && expandedByHover && !shouldKeepPanelOpen(window) {
            // 鼠标移出展开面板时收起
            let elapsed = Date().timeIntervalSince(expandedAt)
            if elapsed > hoverExitCollapseDelay {
                expandedByHover = false
                collapse()
            }
        }

        // 根据鼠标距离动态调整下次轮询频率
        let pillCenterX = window.frame.midX
        let pillCenterY = window.frame.minY + collapsedShapeHeight / 2
        let dx = mouse.x - pillCenterX
        let dy = mouse.y - pillCenterY
        let distance = sqrt(dx * dx + dy * dy)
        adjustHoverPollingSpeed(mouseNear: distance < Self.hoverProximityRange)
    }

    // MARK: - 自动隐藏

    private func cancelExpandedAutoHide() {
        autoHideController.cancel()
    }

    private func shouldKeepPanelOpen(_ window: NotchWindow) -> Bool {
        notesManager.isEditing || isEditingPanelLayout || isPanelInteractionActive || isTaskLinksPresented
            || isChoosingAction || cardMorph.transition != nil || window.isDragging
            || window.attachedSheet != nil
            || (window.childWindows?.contains(where: \.isVisible) ?? false)
            || (window.isKeyWindow && window.firstResponder is NSTextView)
            || RunLoop.current.currentMode == .eventTracking
    }

    /// 键盘和面板按钮共用同一换页入口。
    private func select(_ widget: WidgetType?) {
        cardMorph.selectionRequests.send(widget)
    }

    private func installKeyboardHandler(on window: NotchWindow) {
        window.keyEquivalentHandler = { event in
            guard isExpanded, let action = PanelKeyboardAction.resolve(
                characters: event.charactersIgnoringModifiers, modifiers: event.modifierFlags
            ) else { return false }
            guard !event.isARepeat else { return true }
            guard !isEditingPanelLayout, !isChoosingAction else { return false }
            switch action {
            case .overview:
                select(nil)
            case .tool(let index):
                let widget = WidgetType.allCases[index]
                guard enabledWidgets.contains(widget) else { return false }
                select(widget)
            case .newNote:
                select(.notes)
                notesManager.createNote()
            case .saveNote:
                guard selectedWidget == .notes, notesManager.isEditing else { return false }
                notesManager.flushPendingChanges()
            }
            return true
        }
    }

    private func scheduleExpandedAutoHide() {
        guard let window = resolveNotchWindow() else {
            cancelExpandedAutoHide()
            return
        }
        // 指针停在面板上时挂起倒计时并记账，离开后按剩余时间续上，
        // 而不是把整个延迟重新计一遍——否则每次瞥一眼面板都会重置倒计时。
        let pointerInsidePanel = Self.shouldDeferExpandedAutoHide(
            mouseLocation: NSEvent.mouseLocation,
            windowFrame: window.frame,
            screenFrame: window.screen?.visibleFrame
        )
        let shouldDefer = shouldKeepPanelOpen(window) || pointerInsidePanel
        autoHideController.update(
            isExpanded: isExpanded && isWindowVisible,
            shouldDefer: shouldDefer,
            // 0 或负值会让自动收起永不触发，面板会一直悬停；旧配置里可能残留 0，在此兜底。
            delay: max(Self.minimumAutoHideDelay, expandedInactivityAutoHideDelay)
        ) {
            // 等待结束时重新检查，避免指针已进入但下一次轮询尚未执行。
            guard isExpanded, isWindowVisible, !shouldKeepPanelOpen(window) else { return }
            guard !Self.shouldDeferExpandedAutoHide(
                mouseLocation: NSEvent.mouseLocation,
                windowFrame: window.frame,
                screenFrame: window.screen?.visibleFrame
            ) else { return }
            collapse()
        }
    }

    // MARK: - 展开面板

    /// 缓存只接收正常内容测量；子视图退出编辑的测量可能早于父级编辑状态回调。
    @MainActor
    static func normalPanelMeasurementSignature(
        layoutStore: PanelLayoutStore, automaticallyFit: Bool, selectedWidget: WidgetType?
    ) -> String {
        PanelGridGeometry.measurementSignature(for: layoutStore.configuration,
            fitsContent: layoutStore.shouldFitDefaultContent(automaticallyFit: automaticallyFit,
                isEditing: false, isOverview: selectedWidget == nil))
    }

    static func acceptedPanelMeasurement(
        _ measurement: ExpandedPanelMeasurement?, width: CGFloat, selectedWidget: WidgetType?,
        enabledWidgets: [WidgetType], layoutSignature: String
    ) -> ExpandedPanelMeasurement? {
        guard let measurement,
              measurement.matches(width: width, selectedWidget: selectedWidget,
                  enabledWidgets: enabledWidgets, layoutSignature: layoutSignature) else { return nil }
        return measurement
    }

    /// 子视图可能先报告新尺寸；导航、宽度或布局回调随后到达时仅丢弃旧上下文。
    static func reconcilePanelMeasurement(
        _ measurement: inout ExpandedPanelMeasurement?, width: CGFloat, selectedWidget: WidgetType?,
        enabledWidgets: [WidgetType], layoutSignature: String
    ) {
        measurement = acceptedPanelMeasurement(measurement, width: width, selectedWidget: selectedWidget,
            enabledWidgets: enabledWidgets, layoutSignature: layoutSignature)
    }

    /// 接受新的内容测量。
    ///
    /// 展开过程中尺寸由 `expand(to:)` 决定，这里不叠加动画；已经稳定展开时用换页弹簧过渡，
    /// 让「概览 → 媒体详情」这类高度变化是平滑的，而不是跳一下。
    private func applyPanelMeasurement(_ measurement: ExpandedPanelMeasurement?) {
        guard let accepted = Self.acceptedPanelMeasurement(measurement,
            width: effectivePanelWidth, selectedWidget: selectedWidget,
            enabledWidgets: enabledWidgets, layoutSignature: panelMeasurementSignature) else { return }
        if isExpanded && showContent && !collapseAnimating { notchWindow?.expansionTiming?.contentReady() }
        if accepted.height.isFinite, accepted.height > 0 {
            lastMeasuredPanelHeight = accepted.height
        }
        guard accepted.differs(from: expandedMeasurement) else { return }
        guard isExpanded, !expandPending, !collapseAnimating, !shouldReduceMotion, cardMorph.transition == nil else {
            expandedMeasurement = accepted
            return
        }
        withAnimation(panelShapeAnimation) {
            expandedMeasurement = accepted
        }
    }

    private func reconcileExpandedMeasurement() {
        Self.reconcilePanelMeasurement(&expandedMeasurement, width: effectivePanelWidth,
            selectedWidget: selectedWidget, enabledWidgets: enabledWidgets, layoutSignature: panelMeasurementSignature)
    }

    /// 面板顶部的物理刘海死区。窗口不在刘海正下方时为空，不影响无刘海屏幕。
    private var panelDeadZone: NotchDeadZone {
        guard isExpanded, let window = notchWindow else { return .none }
        return NotchDeadZone.resolve(for: window)
    }

    private var expandedContent: some View {
        ExpandedPanelView(
            selectedWidget: $selectedWidget,
            cardMorph: cardMorph,
            calendarRecenterTrigger: $calendarRecenterTrigger,
            enabledWidgets: enabledWidgets,
            panelWidth: effectivePanelWidth,
            panelDisplayWidth: panelDisplayWidth,
            mediaManager: mediaManager,
            calendarManager: calendarManager,
            notesManager: notesManager,
            trayManager: trayManager,
            focusSessionManager: focusSessionManager,
            showHistory: showNookFlowHistory,
            historyDisplayLimit: nookFlowHistoryDisplayLimit,
            onCreateLinkedNote: createLinkedNote,
            onLinkTrayFiles: linkTrayFiles,
            onEndSession: endFocusSession,
            onOpenNote: openLinkedNote,
            onOpenFile: openLinkedFile,
            onStartFocus: startFocusSession,
            onInteractionChanged: { isPanelInteractionActive = $0 },
            onLinksPresentationChanged: { presented in
                isTaskLinksPresented = presented
                if presented { cancelExpandedAutoHide() }
                else if isExpanded { scheduleExpandedAutoHide() }
            },
            onSettings: openSettingsWindow,
            onClose: { collapse(force: true) },
            onMeasurement: { applyPanelMeasurement($0) },
            deadZone: panelDeadZone,
            layoutStore: panelLayoutStore,
            editRequest: layoutEditRequest,
            onEditRequestHandled: { layoutEditRequest = 0 },
            focusResources: focusResources,
            pendingTasks: taskInbox,
            activityCoordinator: activityCoordinator,
            onEditingChanged: { editing in
                if editing && !isEditingPanelLayout {
                    editingViewportHeight = min(availablePanelSize.height, max(560, naturalExpandedHeight))
                }
                isEditingPanelLayout = editing
                if editing { cancelExpandedAutoHide() }
                else {
                    editingViewportHeight = nil
                    // 结束编辑的测量可能先于这个回调到达，不能清掉已收到的正常布局高度。
                    reconcileExpandedMeasurement()
                    if isExpanded { scheduleExpandedAutoHide() }
                }
            },
            overviewWidth: panelWidth(for: nil),
            mediaWidth: panelWidth(for: .media),
            visiblePanelHeight: naturalExpandedHeight,
            transitionAvailableHeight: availablePanelSize.height,
            transitionManualHeight: panelBaseHeight,
            onMediaWindowSizeChanged: { scheduleExpandedWindowResize() },
            onQuickCapture: taskInbox == nil ? nil : openQuickCapture,
            plugins: pluginStore,
            refreshPlugins: panelRefreshEnabled && isExpanded && showContent,
            onOpenPlugins: { openPluginCenter(detail: $0) },
            allowsTrayPin: isExpanded && !collapseAnimating
        )
        .environment(\.mediaSeekInteractionEnabled,
            expandedContentOnly || (isExpanded && showContent && isWindowVisible && !isEditingPanelLayout))
        .environment(\.mediaAmbientAnimationEnabled,
            !expandedContentOnly && isExpanded && showContent && isWindowVisible && !isEditingPanelLayout)
    }

    private func handleAppearance() {
        AppDelegate.shared?.notesManagerForTermination = notesManager
        panelLayoutStore.reload()
        pluginStore.reload()
        // 上次退出时若开着字幕，这次启动直接恢复；TCC 已授权时不会弹窗。
        if showLiveCaptions {
            captionManager.startIfNeeded()
            pushLyricsToCaption()
        }
        // 缓存 NotchWindow 引用，后续直接使用
        _ = resolveNotchWindow()

        // 如果窗口尚未就绪，递增延迟重试（0.3s → 0.6s → 1.0s）
        if notchWindow == nil {
            let delays: [TimeInterval] = [0.3, 0.6, 1.0]
            for delay in delays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                    guard notchWindow == nil else { return } // 已找到则跳过后续重试
                    if let window = resolveNotchWindow() {
                        islandObscuredByNotch = window.isObscuredByPhysicalNotch()
                        availablePanelSize = window.maximumExpandedContentSize()
                        installKeyboardHandler(on: window)
                        installHandoffHandler(on: window)
                        configureActivityPresentation()
                        consumePanelReveal(on: window)
                    }
                }
            }
        }

        // 检查是否被物理 Notch 遮挡
        if let window = notchWindow {
            islandObscuredByNotch = window.isObscuredByPhysicalNotch()
            isWindowVisible = window.isVisible && window.occlusionState.contains(.visible)
            availablePanelSize = window.maximumExpandedContentSize()
            installKeyboardHandler(on: window)
            installHandoffHandler(on: window)
            if isWindowVisible { restoreCancelledHandoffContentIfNeeded(window: window) }
        }

        // 初始化窗口大小为收起状态（含 Ticker 高度）
        if notchWindow?.handoffState.pendingPreparation == nil {
            resizeCollapsedWindow()
        }

        if isExpanded {
            cachedExpandedShapeHeight = naturalExpandedHeight
        }
        startHoverPolling()
        configureActivityPresentation()
        deadlineMonitor?.refresh()
        loadGifData()
        if let window = notchWindow { consumePanelReveal(on: window) }

        // 应用退出时恢复光标（防止崩溃导致光标残留隐藏）
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if AppDelegate.shared?.discardsPendingNotesOnTermination != true { notesManager.flushPendingChanges() }
                deadlineMonitor?.shutdown()
                NSCursor.arrow.set()
            }
        }
    }

    private func configureActivityPresentation() {
        activityCoordinator.setEnabled(activityNotificationsEnabled)
        let window = resolveNotchWindow()
        let notes = notesManager
        let calendar = calendarManager
        activityCoordinator.configurePresentation { [weak window, weak notes, weak calendar] in
            guard let window, let notes, let calendar else { return false }
            let defaults = UserDefaults.standard
            return PanelActivityPresentationContext(
                isWindowActive: window.activityState.isActive && window.occlusionState.contains(.visible) && !window.isHiddenByUser
                    && !window.isHiddenByIslandSwitch && !window.isSwitchingApps,
                isEditing: notes.isEditing || isPanelInteractionActive || isTaskLinksPresented || isEditingPanelLayout || isChoosingAction,
                isRequestingPermission: calendar.isRequestingAccess,
                hasModalWindow: NSApp.modalWindow != nil,
                hasAttachedSheet: window.attachedSheet != nil,
                hasVisibleChildWindow: window.childWindows?.contains(where: { $0.isVisible }) ?? false,
                isQuietHours: CalendarReminderManager.isQuietHoursActive(
                    enabled: defaults.bool(forKey: "quietHoursEnabled"),
                    start: defaults.string(forKey: "quietHoursStart") ?? "22:00",
                    end: defaults.string(forKey: "quietHoursEnd") ?? "07:00")
            ).allowsPresentation
        }
    }

    private func consumePanelReveal(on window: NotchWindow) {
        guard window.consumePanelReveal() else { return }
        expandedByHover = false
        if isExpanded {
            window.makeKey()
            scheduleExpandedAutoHide()
        } else {
            expand(to: .expanded)
        }
    }

    // MARK: - NookFlow 协调逻辑

    private var nookFlowActions: NookFlowActions {
        NookFlowActions(sessions: focusSessionManager, notes: notesManager, tray: trayManager)
    }

    /// 创建关联笔记 — 立即将返回 Note 的 id 与 title 写入 activeSession 快照
    private func createLinkedNote() -> Bool {
        guard nookFlowActions.createLinkedNote() else { return false }
        selectedWidget = .notes
        return true
    }

    private func openLinkedNote(_ id: UUID) -> Bool {
        guard nookFlowActions.openNote(id) else { return false }
        selectedWidget = .notes
        return true
    }

    private func openLinkedFile(_ file: LinkedFile) -> Bool {
        nookFlowActions.openFile(file)
    }

    /// 关联当前文件架 — 遍历 trayManager.files，立即把每个文件的快照写入 activeSession
    /// 已关联的文件由 Manager 按 id 去重
    private func linkTrayFiles() {
        nookFlowActions.linkTrayFiles()
    }

    /// 结束当前任务会话 — 直接调用 Manager.end()，不回读其他 Manager
    private func endFocusSession() {
        focusSessionManager.end()
    }

    /// 从日历事件启动 NookFlow 会话
    /// 写入 activeSession 后由 @Observable 驱动 expandedHeight 重算，
    /// onChange(of: expandedHeight) 同步窗口尺寸；若面板未展开则展开一次
    private func startFocusSession(from event: EKEvent) {
        // 存储不可用时 start 返回 nil，此时不应展开面板，也不清掉当前选择的工具。
        guard focusSessionManager.start(
            title: event.title ?? "",
            eventIdentifier: event.eventIdentifier,
            scheduledEndAt: event.endDate
        ) != nil else { return }
        selectedWidget = nil
        if !isExpanded {
            expand(to: .expanded)
        }
    }

    private func openSettingsWindow() {
        collapse()
        // 推迟到下一 runloop 打开设置窗口，避免 NSPanel 首次创建 + SettingsView 加载
        // 阻塞主线程导致收起动画前几帧丢帧
        DispatchQueue.main.async {
            AppDelegate.shared?.openPreferences()
        }
    }

    /// Ticker 显示文本优先级：
    /// 1. 等待指定播放器（切换来源的过渡态）
    /// 2. 同步歌词当前行
    /// 3. 纯歌词首句兜底（无时间轴，仍有歌词可读）
    /// 4. 实时字幕当前行
    /// 5. 标题 — 艺术家
    ///
    /// 歌词排在字幕之前：音乐场景下歌词是人工校对过的高等级证据，
    /// 而语音识别转唱腔的准确率明显更低。
    private var tickerText: String {
        if mediaManager.isWaitingForPreferredSource {
            return L10n.waitingForSource(mediaManager.currentSource?.displayName ?? "")
        }
        // 暂停时不出歌词：`currentLyricLine` 是按播放位置算的，暂停后它会定格在
        // 暂停那一刻的那句，看上去就像「没播放却还在识别歌词」。
        if showLyrics, mediaManager.isPlaying {
            let syncedLine = mediaManager.currentLyricLine
            if !syncedLine.isEmpty { return syncedLine }
            let plainPreview = mediaManager.plainLyricPreview
            if !plainPreview.isEmpty { return plainPreview }
        }

        if captionLineActive { return captionManager.line }

        let title = mediaManager.currentTitle
        let artist = mediaManager.currentArtist
        if title.isEmpty && artist.isEmpty { return L10n.nowPlaying }
        else if artist.isEmpty { return title }
        else if title.isEmpty { return artist }
        else { return "\(title) — \(artist)" }
    }

    // MARK: - 实时字幕

    /// 设置项是唯一开关：打开即申请授权并开始捕获，关闭立刻释放 SCStream。
    private func applyCaptionPreference(_ enabled: Bool) {
        if enabled {
            captionManager.startIfNeeded()
            // start 是异步的，这里先把当前歌词交过去；未运行时它会被暂存，启动后补灌。
            pushLyricsToCaption()
        } else {
            Task { await captionManager.stop() }
        }
    }

    /// 把已对齐歌词送进证据链。歌词是 5 级证据，能让证书成立、也能稳定压过识别文本。
    ///
    /// 只有正在播放时才灌入：暂停的歌曲若继续占据 5 级证据，
    /// 用户切去看视频时会发现字幕还是那首歌的，永远回不到视频的声音。
    private func pushLyricsToCaption() {
        guard mediaManager.isPlaying else {
            captionManager.updateLyrics([], signature: "")
            return
        }
        let lyrics = mediaManager.lyricsManager
        let lines = lyrics.syncedLines
        let signature = [
            mediaManager.currentTitle,
            mediaManager.currentArtist,
            "\(lines.count)",
            "\(lines.first?.time ?? -1)",
            "\(lines.last?.time ?? -1)",
        ].joined(separator: "|")
        captionManager.updateLyrics(lines, signature: signature)
    }

    private func loadGifData() {
        let defaults = UserDefaults.standard
        let selectedName = defaults.string(forKey: "selectedGifName")
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let bookmarkData = defaults.data(forKey: "customGifBookmark")
        gifLoadGeneration += 1
        let generation = gifLoadGeneration
        Task { @MainActor in
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try GifResource.selectedData(selectedName: selectedName, appSupport: appSupport, bookmarkData: bookmarkData)
                }.value
                guard generation == gifLoadGeneration else { return }
                cachedGifData = data
            } catch {
                guard generation == gifLoadGeneration else { return }
                // 加载失败时保留上一份已验证缓存和用户选择，设置页可显示错误。
                NotificationCenter.default.post(name: GifResource.loadFailureNotification, object: nil, userInfo: [
                    "message": L10n.gifLoadFailed(selectedName ?? "GIF", reason: error.localizedDescription)
                ])
            }
        }
    }
}

// MARK: - 收起状态视图

struct CollapsedPillView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDragTargeted = false

    let isExpanded: Bool
    let isPlaying: Bool
    let albumArt: NSImage?
    let albumArtData: Data?
    /// 播放器不上报封面时的占位图标（来源应用图标）。
    var sourceIcon: NSImage? = nil
    let artworkVersion: Int
    let gifData: Data?
    let containerWidth: CGFloat
    let containerHeight: CGFloat
    let onTap: () -> Void
    var onFileDrop: (([NSItemProvider]) -> Bool)?
    var activitySummary: String? = nil

    /// 内容区域的可用高度（减去上下 padding）
    private var contentHeight: CGFloat { containerHeight - 12 }
    /// 封面和 GIF 的尺寸（取可用高度与默认高度的较小值，保持协调比例）
    private var iconSize: CGFloat { min(contentHeight, 24) }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                // 左侧：专辑封面；播放器不提供封面时退回来源应用图标
                if let nsImage = albumArt ?? sourceIcon {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .id(artworkVersion)
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.1))
                        .frame(width: iconSize, height: iconSize)
                }

                Spacer(minLength: 6)
                if activitySummary != nil {
                    Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                        .padding(.trailing, 6)
                }

                // 右侧：自定义 GIF 或默认音频波形
                if let gifData {
                    GifView(gifData: gifData, isPlaying: isPlaying, targetSize: NSSize(width: iconSize, height: iconSize))
                        .frame(width: iconSize, height: iconSize)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    MusicVisualizerView(
                        isPlaying: isPlaying,
                        barCount: 4,
                        barColor: IslandStyle.tertiaryText(for: colorScheme)
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .help(activitySummary.map { L10n.activityExpandHint($0) } ?? "")
        .accessibilityHint(activitySummary.map { L10n.activityExpandHint($0) } ?? "")
        .onDrop(of: [.fileURL], isTargeted: $isDragTargeted) { providers in
            // 收起状态拖入文件：展开面板 + 接受文件
            if !isExpanded { onTap() }
            return onFileDrop?(providers) ?? false
        }
    }
}

// MARK: - Preview

#if !XNOOK_DISABLE_PREVIEWS
#Preview {
    NotchContentView()
        .frame(width: 420, height: 250)
        .background(Color.black)
}
#endif
