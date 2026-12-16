import AppKit
import QuartzCore

extension Notification.Name {
    static let xnookHandoffLayoutDidUnlock = Notification.Name("xnookHandoffLayoutDidUnlock")
}

@MainActor
final class NotchWindow: NSPanel {
    static let maxExpandedWidth: CGFloat = 1_600
    static let maxExpandedHeight: CGFloat = 900
    private static let defaultWidth: CGFloat = 220
    private static let defaultHeight: CGFloat = 50

    private static let expandedPadding: CGFloat = 8
    private static let collapsedHitHeight: CGFloat = 32

    static func islandTopOffset(for _: NSScreen) -> CGFloat { 0 }

    /// 窗口向上延伸的像素数，使屏幕顶端在窗口内部而非边缘
    /// 避免 setFrame 偏差或抗锯齿导致顶部出现 1px 缝隙；内容顶部 padding 会覆盖此越界量，可见区无空隙
    /// 4px 已足够覆盖 setFrame 偏差与抗锯齿，同时减少内容空间浪费
    static let windowTopExtension: CGFloat = 4

    /// 展开面板可见高度上限，保留窗口边距并避免超出当前屏幕。
    static func maximumExpandedContentHeight(for screen: NSScreen? = NSScreen.main) -> CGFloat {
        let screenHeight = screen?.visibleFrame.height ?? maxExpandedHeight
        return maximumExpandedContentHeight(forScreenHeight: screenHeight)
    }

    static func maximumExpandedContentHeight(forScreenHeight screenHeight: CGFloat) -> CGFloat {
        guard screenHeight.isFinite else { return maxExpandedHeight }
        let availableHeight = screenHeight - expandedPadding - windowTopExtension
        return max(1, min(maxExpandedHeight, availableHeight))
    }

    static func maximumExpandedContentWidth(forScreenWidth screenWidth: CGFloat) -> CGFloat {
        guard screenWidth.isFinite else { return maxExpandedWidth }
        return max(1, min(maxExpandedWidth, screenWidth - expandedPadding * 2))
    }

    func maximumExpandedContentSize() -> CGSize {
        Self.maximumExpandedContentSize(on: layoutScreen())
    }

    /// 设置页只读当前窗口所在屏的上限，不参与鼠标跟随或更新屏幕跟踪状态。
    static func maximumExpandedContentSize(on screen: NSScreen?) -> CGSize {
        let width = screen.map { Self.maximumExpandedContentWidth(forScreenWidth: $0.visibleFrame.width) }
            ?? Self.maxExpandedWidth
        let height = screen.map { Self.maximumExpandedContentHeight(for: $0) }
            ?? Self.maxExpandedHeight
        return CGSize(width: width, height: height)
    }

    func isObscuredByPhysicalNotch() -> Bool {
        guard let screen = self.screen else { return false }
        if #available(macOS 14.0, *) {
            guard screen.safeAreaInsets.top > 0 else { return false }
        } else {
            return false
        }
        let sf = screen.frame
        let wf = frame
        let topAligned = abs(wf.maxY - sf.maxY) < 4
        let inCenterBand = abs(wf.midX - sf.midX) < sf.width * 0.22
        return topAligned && inCenterBand
    }

    var customX: CGFloat?
    var keyEquivalentHandler: ((NSEvent) -> Bool)?
    private(set) var isDragging = false {
        didSet { if oldValue != isDragging { synchronizeActivity() } }
    }
    private var dragTracking = false
    private var dragStartWindowX: CGFloat = 0
    private var dragStartMouseX: CGFloat = 0
    private let pointerLocation: () -> NSPoint
    private let defaults: UserDefaults
    private let markVisible: @MainActor () -> Void
    private let onExplicitShow: @MainActor () -> Void
    private let fullscreenProbe: (@Sendable () async -> Bool)?
    struct HandoffEnvironment {
        var reduceMotion: () -> Bool
        var orderFront: (NotchWindow) -> Void
        var orderOut: (NotchWindow) -> Void
        var animateIncoming: ((IslandSwitchMotion?, Bool, @escaping @MainActor () -> Void) -> Void)? = nil
        var animateOutgoing: ((IslandSwitchMotion?, Bool, @escaping @MainActor () -> Void) -> Void)? = nil
        /// 原生隐藏返回后的观测点，视觉复位尚未发生。
        var didHide: ((NotchWindow) -> Void)? = nil
        var peerIsVisible: @MainActor () -> Bool = {
            let switcher = AppSwitcher.shared
            return switcher.otherIslandNames.contains { switcher.isIslandVisible(named: $0) }
        }
        var scheduleTimeout: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { delay, action in
            let work = DispatchWorkItem { action() }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return { work.cancel() }
        }
    }
    private let handoffEnvironment: HandoffEnvironment
    private(set) var handoffState = IslandHandoffState()
    var isHandoffLayoutLocked: Bool { handoffState.isPresentingInbound || handoffState.isFadingOut || isInteractiveSwitchPreviewActive }
    private var handoffPreparationHandler: (@MainActor (UInt64) -> Void)?
    private var handoffPrepared: (@MainActor (UInt64) -> Void)?
    private var cancelHandoffTimeout: (() -> Void)?
    private lazy var islandSlideAnimator = IslandSlideAnimator(viewProvider: { [weak self] in self?.contentView })
    var switchGeometry: IslandSwitchGeometry? { IslandSlideAnimator.geometry(in: contentView) }
    private(set) var inboundSwitchMotion: IslandSwitchMotion?
    private(set) var isPreviewingIslandSwitch = false
    var isCollapsedPreviewReady = false
    private(set) var isInteractiveSwitchPreviewActive = false
    private var linkedPreviewController: LinkedIslandPreviewController?
    private var linkedOriginalContentAlpha: CGFloat?
    private var visibilityGeneration: UInt64 = 0
    let activityState = PanelActivityState()
    private var isTornDown = false
    private var isClosed = false

    /// AppKit 可能暂时保留已关闭的旧窗口。仅隐藏的待接管小岛仍是有效宿主。
    static func contentHost(owner: NotchWindow?, cached: NotchWindow?,
                            windows: @autoclosure () -> [NSWindow]) -> NotchWindow? {
        func available(_ window: NotchWindow) -> Bool { !window.isTornDown && !window.isClosed }
        if let owner, available(owner) { return owner }
        if let cached, available(cached) { return cached }
        return windows().lazy.compactMap { $0 as? NotchWindow }.first(where: available)
    }
    private lazy var mouseTracking = PanelMouseTrackingController { [weak self] in
        self?.followMouseIfScreenChanged()
    }
    private var lastActiveScreenID: CGDirectDisplayID?

    /// 横滑切换手势识别器
    let swipeRecognizer = SwipeGestureRecognizer()
    private var scrollExpandGesture = ScrollExpandGesture()
    var expansionTiming: PanelExpansionTiming?
    private var swipeOwnershipGate = IslandSwipeOwnershipGate()
    /// 灵动岛当前状态（由 NotchContentView 同步）
    var islandState: IslandState = .collapsed {
        didSet {
            if islandState != .collapsed {
                scrollExpandGesture.suppressUntilNextGesture()
                cancelIslandSwitchPreview(animated: false)
            }
        }
    }
    /// 正在切换应用时临时禁用 activeSpaceDidChange 的自动显示
    var isSwitchingApps: Bool {
        get { activityState.isSwitchingApps }
        set {
            if newValue != activityState.isSwitchingApps {
                visibilityGeneration &+= 1
                // 入站动画结束后即使鼠标静止、窗口尺寸没变，也要让常驻插件恢复刷新。
                activityState.isSwitchingApps = newValue
            }
            if newValue {
                scrollExpandGesture.suppressUntilNextGesture()
                expansionTiming?.cancel()
            }
        }
    }
    /// 已让位给另一个灵动岛，收到显式显示命令前禁止自动显示
    var isHiddenByIslandSwitch = false {
        didSet {
            if oldValue != isHiddenByIslandSwitch { visibilityGeneration &+= 1 }
        }
    }
    /// 用户主动隐藏后，不应因桌面或全屏状态变化重新出现
    private(set) var isHiddenByUser = false
    private(set) var lastExplicitShowTime: TimeInterval = 0
    private(set) var hasPendingPanelReveal = false

    // MARK: - Init

    init(
        pointerLocation: @escaping () -> NSPoint = { NSEvent.mouseLocation },
        defaults: UserDefaults = .standard,
        markVisible: @escaping @MainActor () -> Void = {
            if let currentIsland = AppSwitcher.shared.currentIsland {
                IslandIntegrationSettings.markVisible(currentIsland)
            }
        },
        onExplicitShow: @escaping @MainActor () -> Void = { AppSwitcher.shared.cancelSwitch() },
        fullscreenProbe: (@Sendable () async -> Bool)? = nil,
        handoffEnvironment: HandoffEnvironment? = nil
    ) {
        self.pointerLocation = pointerLocation
        self.defaults = defaults
        self.markVisible = markVisible
        self.onExplicitShow = onExplicitShow
        self.fullscreenProbe = fullscreenProbe
        self.handoffEnvironment = handoffEnvironment ?? HandoffEnvironment(
            reduceMotion: {
                defaults.bool(forKey: "reduceMotion") || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            },
            orderFront: { $0.orderFrontRegardless() },
            orderOut: { $0.orderOut(nil) }
        )
        let width = Self.defaultWidth
        let height = Self.defaultHeight
        let initialScreen = Self.bestScreen(in: NSScreen.screens, at: pointerLocation())
        let initialFrame: NSRect
        if let screen = initialScreen {
            initialFrame = Self.dockedFrame(on: screen, width: width, height: height)
        } else {
            initialFrame = Self.fallbackFrame(width: width, height: height)
        }

        super.init(
            contentRect: initialFrame,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar + 2
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        isMovableByWindowBackground = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        isRestorable = false
        setFrameAutosaveName("")

        lastActiveScreenID = initialScreen.flatMap(Self.displayID)

        applySpaceBehavior()

        contentView = FlippedView(frame: .zero)
        contentView?.wantsLayer = true
        contentView?.layer?.backgroundColor = .clear

        NotificationCenter.default.addObserver(
            self, selector: #selector(screenDidChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )

        NotificationCenter.default.addObserver(self, selector: #selector(stopInteractivePreviewForContextChange),
            name: NSApplication.didHideNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(stopInteractivePreviewForContextChange),
            name: NSWorkspace.willSleepNotification, object: nil)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemWillSleep),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: - Window Visibility

    override func orderFrontRegardless() {
        guard !isTornDown else { return }
        super.orderFrontRegardless()
        synchronizeActivity()
    }

    override func orderFront(_ sender: Any?) {
        guard !isTornDown else { return }
        super.orderFront(sender)
        synchronizeActivity()
    }

    override func orderOut(_ sender: Any?) {
        scrollExpandGesture.reset()
        expansionTiming?.cancel()
        cancelHandoffPresentation(resetVisuals: false)
        super.orderOut(sender)
        handoffEnvironment.didHide?(self)
        resetHandoffVisuals()
        synchronizeActivity()
    }

    override func close() {
        scrollExpandGesture.reset()
        expansionTiming?.cancel()
        hasPendingPanelReveal = false
        isClosed = true
        visibilityGeneration &+= 1
        cancelHandoffPresentation(resetVisuals: false)
        super.close()
        handoffEnvironment.didHide?(self)
        resetHandoffVisuals()
        synchronizeActivity()
    }

    func tearDown() {
        guard !isTornDown else { return }
        isTornDown = true
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        close()
        mouseTracking.setActive(false)
    }

    private func synchronizeActivity() {
        activityState.setWindowVisible(isVisible && !isClosed && !isTornDown)
        mouseTracking.setActive(activityState.isActive && !isDragging)
    }

    @objc private func systemWillSleep(_ note: Notification) {
        visibilityGeneration &+= 1
        cancelIslandSwitchPreview(animated: false)
        activityState.setSystemAwake(false)
        mouseTracking.setActive(false)
    }

    @objc private func systemDidWake(_ note: Notification) {
        guard !isTornDown else { return }
        recoverOffscreenPosition()
        activityState.setSystemAwake(true)
        synchronizeActivity()
    }

    func showWindow() {
        guard !isTornDown else { return }
        isClosed = false
        cancelHandoffPresentation()
        lastExplicitShowTime = Date().timeIntervalSince1970
        onExplicitShow()
        visibilityGeneration &+= 1
        isHiddenByIslandSwitch = false
        isHiddenByUser = false
        markVisible()
        orderFrontForPresentation()
    }
    func hideWindow() {
        hasPendingPanelReveal = false
        cancelHandoffPresentation(resetVisuals: false)
        visibilityGeneration &+= 1
        isHiddenByUser = true
        handoffEnvironment.orderOut(self)
        resetHandoffVisuals()
    }
    func hideWindowForIslandSwitch(animated: Bool = true, motion: IslandSwitchMotion? = nil) {
        hasPendingPanelReveal = false
        guard !isHiddenByIslandSwitch || handoffState.isFadingOut else { return }
        guard let generation = handoffState.beginFadeOut() else { return }
        isPreviewingIslandSwitch = false
        swipeRecognizer.reset()
        swipeOwnershipGate.reset()
        handoffPrepared = nil
        inboundSwitchMotion = nil
        visibilityGeneration &+= 1
        isHiddenByIslandSwitch = true
        isSwitchingApps = true
        scheduleHandoffTimeout(generation: generation) { window in
            // 动画卡住期间对端可能已经退出或移出屏幕，隐藏来源前重新确认。
            if window.handoffEnvironment.peerIsVisible() {
                window.finishHandoffFade(generation: generation)
            } else {
                window.showWindow()
            }
        }
        let reduceMotion = !animated || motion?.reduceMotion == true || handoffEnvironment.reduceMotion()
        let completion: @MainActor () -> Void = { [weak self] in
            self?.finishHandoffFade(generation: generation)
        }
        if let animate = handoffEnvironment.animateOutgoing {
            animate(motion, reduceMotion, completion)
        } else {
            islandSlideAnimator.animateOutgoing(motion: motion, reduceMotion: reduceMotion, completion: completion)
        }
    }
    func toggleVisibility() { isVisible ? hideWindow() : showWindow() }

    /// 隐藏窗口可能尚未建立 SwiftUI 订阅，保留快捷唤出意图直到宿主准备好。
    func requestPanelReveal() {
        guard !isTornDown else { return }
        hasPendingPanelReveal = true
        NotificationCenter.default.post(name: .xnookRevealPanel, object: self)
    }

    func consumePanelReveal() -> Bool {
        guard hasPendingPanelReveal, !isTornDown, !isHiddenByUser, !isHiddenByIslandSwitch else { return false }
        hasPendingPanelReveal = false
        return true
    }

    /// 在鼠标所在屏幕显示窗口（URL Scheme 唤醒时调用）
    func showAtMouseScreen() {
        cancelHandoffPresentation()
        presentAtMouseScreen()
    }

    private func presentAtMouseScreen(reposition: Bool = true, beforeOrdering: (() -> Void)? = nil) {
        guard !isTornDown else { return }
        isClosed = false
        alphaValue = 1
        lastExplicitShowTime = Date().timeIntervalSince1970
        onExplicitShow()
        visibilityGeneration &+= 1
        isHiddenByIslandSwitch = false
        isHiddenByUser = false
        markVisible()
        if reposition { positionAtMouseScreen() }
        beforeOrdering?()
        orderFrontForPresentation()
    }

    private func orderFrontForPresentation() {
        recoverOffscreenPosition()
        handoffEnvironment.orderFront(self)
        NotificationCenter.default.post(name: .xnookWindowDidPresent, object: self)
    }

    private func positionAtMouseScreen() {
        let screens = NSScreen.screens
        guard let target = Self.bestScreen(in: screens, at: pointerLocation()) else { return }
        repositionOnScreen(target, recenter: !intersectsScreen(in: screens))
    }

    private func recoverOffscreenPosition() {
        let screens = NSScreen.screens
        guard !intersectsScreen(in: screens),
              let target = Self.bestScreen(in: screens, at: pointerLocation()) else { return }
        repositionOnScreen(target, recenter: true)
    }

    private func intersectsScreen(in screens: [NSScreen]) -> Bool {
        screens.contains { !$0.frame.intersection(frame).isEmpty }
    }

    @discardableResult
    func beginInboundHandoff(motion: IslandSwitchMotion? = nil,
                             onPrepared: @escaping @MainActor (UInt64) -> Void) -> UInt64 {
        linkedPreviewController?.reset()
        guard !isTornDown else { return handoffState.generation }
        hasPendingPanelReveal = false
        let generation = handoffState.beginInbound()
        inboundSwitchMotion = motion
        isPreviewingIslandSwitch = false
        handoffPrepared = onPrepared
        visibilityGeneration &+= 1
        isHiddenByIslandSwitch = false
        isSwitchingApps = true
        swipeRecognizer.suppressUntilNextGesture()
        swipeOwnershipGate.reset()
        scheduleHandoffTimeout(generation: generation) { window in
            if window.handoffState.isPresentingInbound {
                window.islandSlideAnimator.reset()
                window.handoffState.releaseHoverSuppression()
                window.finishInboundHandoff(generation: generation)
            } else {
                // 准备尚未完成，源岛仍持有显示权。撤销请求，不发送已显示回执。
                window.isHiddenByIslandSwitch = !window.isVisible
                window.cancelHandoffPresentation()
                window.handoffState.releaseHoverSuppression()
                NotificationCenter.default.post(name: .xnookHandoffLayoutDidUnlock, object: window)
            }
        }
        handoffPreparationHandler?(generation)
        // 冷启动窗口尚未显示；强制建立 SwiftUI 树以安装准备处理器。
        contentView?.layoutSubtreeIfNeeded()
        return generation
    }

    func installHandoffPreparationHandler(_ handler: @escaping @MainActor (UInt64) -> Void) {
        handoffPreparationHandler = handler
        if let generation = handoffState.pendingPreparation { handler(generation) }
    }

    func removeHandoffPreparationHandler() { handoffPreparationHandler = nil }

    @discardableResult
    func completeInboundHandoffPreparation(generation: UInt64) -> Bool {
        guard isCurrentHandoff(generation), handoffState.pendingPreparation == generation else { return false }
        // 最终屏幕位置也属于准备阶段，布局期间的旧坐标不能解除 hover 门控。
        positionAtMouseScreen()
        contentView?.layoutSubtreeIfNeeded()
        guard handoffState.consumePreparation(generation) else { return false }
        let prepared = handoffPrepared
        handoffPrepared = nil
        prepared?(generation)
        return true
    }

    func showPreparedHandoff(generation: UInt64, motion: IslandSwitchMotion? = nil) {
        guard handoffState.beginPresentation(generation) else { return }
        let motion = motion ?? inboundSwitchMotion
        inboundSwitchMotion = motion
        presentAtMouseScreen(reposition: false) { [self] in
            self.isSwitchingApps = true
            let reduceMotion = motion?.reduceMotion == true || self.handoffEnvironment.reduceMotion()
            let completion: @MainActor () -> Void = { [weak self] in
                self?.finishInboundHandoff(generation: generation)
            }
            if let animate = self.handoffEnvironment.animateIncoming {
                animate(motion, reduceMotion, completion)
            } else {
                self.islandSlideAnimator.animateIncoming(motion: motion, reduceMotion: reduceMotion, completion: completion)
            }
        }
    }

    private func finishInboundHandoff(generation: UInt64) {
        guard handoffState.finishPresentation(generation) else { return }
        stopHandoffTimeout()
        inboundSwitchMotion = nil
        isSwitchingApps = false
        NotificationCenter.default.post(name: .xnookHandoffLayoutDidUnlock, object: self)
    }

    func isCurrentHandoff(_ generation: UInt64) -> Bool { handoffState.generation == generation }

    /// 取消准备后的内容只由普通重新显示恢复，不能覆盖新入站淡入或出站淡出。
    func canRestoreHandoffContent(after cancelledGeneration: UInt64) -> Bool {
        !isCurrentHandoff(cancelledGeneration)
            && handoffState.pendingPreparation == nil
            && handoffState.pendingPresentation == nil
            && !handoffState.isPresentingInbound
            && !handoffState.isFadingOut
            && !isHiddenByIslandSwitch
            && !isHiddenByUser
    }

    func observeHandoffPointer(isInside: Bool) -> Bool {
        if isInteractiveSwitchPreviewActive { return true }
        if isPreviewingIslandSwitch || swipeRecognizer.isActive {
            if !isInside || !isVisible {
                cancelIslandSwitchPreview()
            } else if isPreviewingIslandSwitch, swipeRecognizer.isActive,
                      !swipeOwnershipGate.canContinuePreview(
                        now: ProcessInfo.processInfo.systemUptime,
                        probe: { isFrontmostIslandWindow() }
                      ) {
                cancelIslandSwitchPreview()
            }
        }
        return handoffState.observePointer(isInside: isInside)
    }

    @objc private func stopInteractivePreviewForContextChange(_ note: Notification) {
        guard isInteractiveSwitchPreviewActive, linkedPreviewController?.phase != .committing else { return }
        swipeRecognizer.reset()
        swipeOwnershipGate.reset()
        linkedPreviewController?.reset(afterWindowHidden: !isVisible || NSApp.isHidden)
    }

    /// 测试按钮与真实手势共用同一画布，不能只验证旧的淡入淡出路径。
    func startLinkedIslandSwitch(direction: SwipeDirection) -> Bool {
        if let linkedPreviewController, linkedPreviewController.phase != .idle {
            if linkedPreviewController.phase == .returning || linkedPreviewController.phase == .finishing {
                linkedPreviewController.beginGesture()
            }
            linkedPreviewController.commit(direction: direction)
            return true
        }
        guard beginLinkedIslandPreview(translation: 0) else { return false }
        linkedPreviewController?.commit(direction: direction)
        return true
    }

    private func beginLinkedIslandPreview(translation: CGFloat) -> Bool {
        guard isVisible, islandState == .collapsed, isCollapsedPreviewReady,
              AppSwitcher.shared.canSwitchToAnotherIsland,
              !isSwitchingApps, !isDragging, !handoffEnvironment.reduceMotion(),
              let current = AppSwitcher.shared.currentIsland else { return false }
        if linkedPreviewController == nil { linkedPreviewController = makeLinkedPreviewController(current: current) }
        linkedPreviewController?.update(translation: translation)
        return true
    }

    private func makeLinkedPreviewController(current: IslandApp) -> LinkedIslandPreviewController {
        let peer: IslandApp = current == .xisland ? .xnook : .xisland
        return LinkedIslandPreviewController(environment: .init(
            requestTarget: { completion in
                guard LinkedIslandPreviewService.runningPeer(for: current)?.pid == ProcessInfo.processInfo.processIdentifier,
                      let target = LinkedIslandPreviewService.runningPeer(for: peer) else { return nil }
                do {
                    let pending = try LinkedIslandPreviewTransport.begin(expectedTarget: target) { result in
                        switch result {
                        case .success(let snapshot): completion(snapshot)
                        case .failure: completion(nil)
                        }
                    }
                    DistributedNotificationCenter.default().postNotificationName(
                        LinkedIslandPreviewService.notificationName(for: peer), object: nil,
                        userInfo: pending.request.userInfo, deliverImmediately: true)
                    return { pending.cancel() }
                } catch {
                    // 能力/连接不可用时，不产生预览；松手仍可使用原有安全切换。
                    return nil
                }
            },
            captureSource: { [weak self] in
                guard let self, self.isVisible, self.islandState == .collapsed,
                      self.isCollapsedPreviewReady, let view = self.contentView,
                      let outline = self.switchGeometry else { return nil }
                do { return try LinkedIslandPreviewCanvas.capture(view: view, outline: outline) }
                catch is LinkedIslandPreviewCanvas.CaptureError { return nil }
                catch {
                    NSLog("Linked source capture failed (%@)", String(reflecting: type(of: error)))
                    return nil
                }
            },
            makeCanvas: { source, target in LinkedIslandPreviewCanvas(source: source, target: target) },
            hideLiveContent: { [weak self] hidden in
                guard let self, let content = self.contentView else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                defer { CATransaction.commit() }
                if hidden {
                    if self.linkedOriginalContentAlpha == nil { self.linkedOriginalContentAlpha = content.alphaValue }
                    content.alphaValue = 0
                } else if let alpha = self.linkedOriginalContentAlpha {
                    content.alphaValue = alpha
                    self.linkedOriginalContentAlpha = nil
                }
            },
            blockInteraction: { [weak self] active in
                guard let self else { return }
                if active && !self.isInteractiveSwitchPreviewActive { self.handoffState.cancelPresentation() }
                self.isInteractiveSwitchPreviewActive = active
                self.isSwitchingApps = active
            },
            switchToPeer: { direction, alreadyAnimated in
                AppSwitcher.shared.switchToIsland(named: peer.rawValue,
                    direction: alreadyAnimated ? direction : nil, animationAlreadyPresented: alreadyAnimated)
            },
            peerIsVisible: { AppSwitcher.shared.isIslandVisible(named: peer.rawValue) },
            didFinish: { [weak self] in
                guard let self else { return }
                if self.linkedPreviewController?.ownsGesture != true {
                    self.swipeRecognizer.reset()
                    self.swipeOwnershipGate.reset()
                }
                NotificationCenter.default.post(name: .xnookHandoffLayoutDidUnlock, object: self)
                if self.isVisible && !NSApp.isHidden && !self.isHiddenByIslandSwitch {
                    NotificationCenter.default.post(name: .xnookDidFinishInteractivePreview, object: self)
                }
            },
            cancelCommit: { AppSwitcher.shared.cancelSwitch() },
            yieldToVisiblePeer: { [weak self] in self?.hideWindowForIslandSwitch(animated: false) },
            sourceContextIsValid: { [weak self] snapshot in
                guard let self, self.isVisible, !NSApp.isHidden, self.islandState == .collapsed,
                      let screen = self.screen,
                      (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == snapshot.outline.displayID,
                      screen.frame.contains(NSEvent.mouseLocation) else { return false }
                let visibleFrame = self.frame.intersection(screen.frame)
                let tolerance = 2 / snapshot.scale
                return abs(visibleFrame.minX - snapshot.frame.minX) <= tolerance
                    && abs(visibleFrame.minY - snapshot.frame.minY) <= tolerance
                    && abs(visibleFrame.width - snapshot.frame.width) <= tolerance
                    && abs(visibleFrame.height - snapshot.frame.height) <= tolerance
            }
        ))
    }

    /// 隐藏路径先淘汰事务，待原生窗口退出屏幕后再复位可见层。
    private func cancelHandoffPresentation(resetVisuals: Bool = true) {
        stopHandoffTimeout()
        handoffState.cancelPresentation()
        handoffPrepared = nil
        inboundSwitchMotion = nil
        isPreviewingIslandSwitch = false
        swipeRecognizer.reset()
        swipeOwnershipGate.reset()
        if resetVisuals { resetHandoffVisuals() }
        isSwitchingApps = false
    }

    private func resetHandoffVisuals() {
        linkedPreviewController?.reset(afterWindowHidden: !isVisible)
        islandSlideAnimator.reset()
        alphaValue = 1
    }

    private func finishHandoffFade(generation: UInt64) {
        guard handoffState.finishFadeOut(generation) else { return }
        stopHandoffTimeout()
        handoffEnvironment.orderOut(self)
        islandSlideAnimator.reset()
        alphaValue = 1
        isSwitchingApps = false
        NotificationCenter.default.post(name: .xnookHandoffLayoutDidUnlock, object: self)
    }

    private func scheduleHandoffTimeout(generation: UInt64, recover: @escaping @MainActor (NotchWindow) -> Void) {
        stopHandoffTimeout()
        cancelHandoffTimeout = handoffEnvironment.scheduleTimeout(10) { [weak self] in
            guard let self, self.isCurrentHandoff(generation), self.isSwitchingApps,
                  self.handoffState.pendingPreparation == generation || self.handoffState.pendingPresentation == generation
                    || self.handoffState.isPresentingInbound || self.handoffState.isFadingOut else { return }
            NSLog("[XNook] island handoff timed out, recovering window")
            recover(self)
        }
    }

    private func stopHandoffTimeout() {
        cancelHandoffTimeout?()
        cancelHandoffTimeout = nil
    }

    func isFrontmostIslandWindow() -> Bool {
        IslandWindowOwnership.isFrontmostIslandWindow(
            self,
            bundleIdentifiers: ["com.meteorkid.xnook", "dev.xisland.app"]
        )
    }

    func previewIslandSwitch(translation: CGFloat) {
        guard translation.isFinite, islandState == .collapsed, !isSwitchingApps else { return }
        isPreviewingIslandSwitch = true
        islandSlideAnimator.preview(translation: translation, width: contentView?.bounds.width ?? frame.width,
                                    reduceMotion: handoffEnvironment.reduceMotion())
    }

    func cancelIslandSwitchPreview(animated: Bool = true) {
        if let linkedPreviewController, linkedPreviewController.phase != .idle {
            // 真实显示请求发出后只允许失败回滚；普通悬停/按键不能撤销已提交的对端。
            if linkedPreviewController.phase == .committing && isSwitchingApps { return }
            swipeRecognizer.reset()
            swipeOwnershipGate.reset()
            if animated { linkedPreviewController.cancel() }
            else { linkedPreviewController.reset(afterWindowHidden: !isVisible || NSApp.isHidden) }
            return
        }
        guard !isSwitchingApps else { return }
        swipeRecognizer.reset()
        swipeOwnershipGate.reset()
        guard isPreviewingIslandSwitch else { return }
        isPreviewingIslandSwitch = false
        if animated {
            islandSlideAnimator.returnToRest(reduceMotion: handoffEnvironment.reduceMotion())
        } else {
            islandSlideAnimator.reset()
        }
    }

    /// 本地和全局滚动共用所有权与命中检查，纵向滚动继续交给展开逻辑。
    @discardableResult
    func handleIslandSwipe(_ event: NSEvent, deliveredToWindow: Bool = false) -> Bool {
        if let linkedPreviewController, linkedPreviewController.ownsGesture {
            if event.phase.contains(.began) {
                guard IslandIntegrationSettings.isSwipeSwitchEnabled, isVisible, !NSApp.isHidden,
                      islandState == .collapsed,
                      (linkedPreviewController.hitFrame ?? frame).contains(NSEvent.mouseLocation),
                      isFrontmostIslandWindow() else {
                    swipeRecognizer.reset()
                    linkedPreviewController.cancel()
                    return false
                }
                linkedPreviewController.beginGesture()
            }
            let result = swipeRecognizer.handleScroll(event: event)
            switch result {
            case .progress(let translation): linkedPreviewController.update(translation: translation)
            case .triggered(let direction): linkedPreviewController.commit(direction: direction)
            case .cancelled: linkedPreviewController.cancel()
            case .inProgress:
                if !swipeRecognizer.isActive || swipeRecognizer.hasLockedVerticalAxis {
                    linkedPreviewController.cancel()
                }
            }
            return true
        }
        guard !isSwitchingApps else {
            swipeRecognizer.reset()
            swipeOwnershipGate.reset()
            return false
        }
        guard IslandIntegrationSettings.isSwipeSwitchEnabled,
              !isTornDown, !isClosed, !isHiddenByIslandSwitch, !isHiddenByUser,
              IslandWindowOwnership.canHandleGlobalSwipe(
                isVisible: isVisible, isCollapsed: islandState == .collapsed,
                windowFrame: frame, mouseLocation: pointerLocation()
              ) else {
            cancelIslandSwitchPreview()
            return false
        }
        guard swipeOwnershipGate.canHandleEvent(
            isNewGesture: event.phase.contains(.began),
            isGestureActive: swipeRecognizer.isActive,
            now: ProcessInfo.processInfo.systemUptime,
            probe: { deliveredToWindow || isFrontmostIslandWindow() }
        ) else {
            cancelIslandSwitchPreview()
            return false
        }
        let wasConsuming = swipeRecognizer.consumesHorizontalScroll
        switch swipeRecognizer.handleScroll(event: event) {
        case .inProgress:
            if !swipeRecognizer.isActive { swipeOwnershipGate.reset() }
            return swipeRecognizer.consumesHorizontalScroll
        case .progress(let translation):
            if beginLinkedIslandPreview(translation: translation) { return true }
            // 不支持预览时保持真实窗口不动，松手后仍走安全显示交接。
            return true
        case .cancelled:
            cancelIslandSwitchPreview()
            return wasConsuming
        case .triggered(let direction):
            swipeOwnershipGate.reset()
            if AppSwitcher.shared.canSwitchToAnotherIsland {
                AppSwitcher.shared.switchToNextIsland(direction: direction)
            } else {
                cancelIslandSwitchPreview()
            }
            return true
        }
    }

    /// AppKit 分别把本应用与其他应用的滚动交给窗口和全局监听，两条入口共用一次判定。
    @discardableResult
    func handleIslandScroll(_ event: NSEvent, deliveredToWindow: Bool = false) -> Bool {
        let timing = expansionTiming
        let receivedAt = timing.map { _ in ProcessInfo.processInfo.systemUptime }
        let horizontalHandled = handleIslandSwipe(event, deliveredToWindow: deliveredToWindow)
        // 判轴期间，起步轻微偏横的手势仍可继续累计；横向一旦接管立即清空。
        if horizontalHandled && (!swipeRecognizer.isDecidingAxis || isInteractiveSwitchPreviewActive) {
            timing?.discardPendingSwipe()
            scrollExpandGesture.suppressUntilNextGesture()
            return true
        }
        let hitFrame = NSRect(x: frame.minX, y: frame.minY, width: frame.width,
            height: max(frame.height, (screen?.frame.maxY ?? frame.maxY) - frame.minY))
        guard islandState == .collapsed, isVisible, !NSApp.isHidden, !isSwitchingApps,
              !isTornDown, !isClosed, !isHiddenByUser, !isHiddenByIslandSwitch, !isDragging,
              defaults.bool(forKey: "scrollDownToExpandPanel") else {
            timing?.discardPendingSwipe()
            scrollExpandGesture.suppressUntilNextGesture()
            return horizontalHandled
        }
        guard hitFrame.contains(pointerLocation()) else {
            timing?.discardPendingSwipe()
            scrollExpandGesture.leaveHitRegion(isNewGesture: event.phase.contains(.began))
            return horizontalHandled
        }
        if let receivedAt { timing?.receiveScroll(event, at: receivedAt) }
        // 不论自然滚动设置如何，正值都表示手指向下。
        let downDelta = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        let hasOwnership = deliveredToWindow || swipeOwnershipGate.ownsGesture
        let shouldExpand = scrollExpandGesture.handle(deltaX: event.scrollingDeltaX, downDelta: downDelta,
            isPrecise: event.hasPreciseScrollingDeltas, phase: event.phase,
            momentumPhase: event.momentumPhase) {
                // 本地事件已由 AppKit 命中，已判过的全局手势沿用横滑所有权。
                !horizontalHandled && (hasOwnership || isFrontmostIslandWindow())
            }
        guard shouldExpand else { return horizontalHandled }
        timing?.recognizeSwipe()
        NotificationCenter.default.post(name: .xnookScrollDown, object: nil)
        return true
    }

    // MARK: - Screen Tracking

    private func followMouseIfScreenChanged() {
        guard !isInteractiveSwitchPreviewActive else { return }
        guard activityState.isActive, !isDragging else { return }
        let mouseLocation = pointerLocation()
        guard let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }),
              let screenID = Self.displayID(mouseScreen)
        else { return }

        if screenID != lastActiveScreenID {
            lastActiveScreenID = screenID
            guard !dragTracking else { return }
            repositionOnScreen(mouseScreen)
        }
    }

    private func pauseMouseTracking() {
        mouseTracking.setActive(false)
    }

    private func resumeMouseTracking() {
        mouseTracking.setActive(activityState.isActive && !isDragging)
    }

    private func repositionOnScreen(_ screen: NSScreen, recenter: Bool = false) {
        lastActiveScreenID = Self.displayID(screen)
        if recenter { customX = nil }
        let currentFrame = frame
        let x: CGFloat
        if let cx = customX, cx.isFinite {
            let center = Self.mappedCenterX(cx, from: self.screen?.frame ?? screen.frame, to: screen.frame)
            customX = center
            x = max(screen.frame.origin.x,
                    min(center - currentFrame.width / 2,
                        screen.frame.origin.x + screen.frame.width - currentFrame.width))
        } else {
            x = screen.frame.origin.x + (screen.frame.width - currentFrame.width) / 2
        }
        let screenTop = screen.frame.origin.y + screen.frame.height - Self.islandTopOffset(for: screen)
        // 窗口向上延伸，使屏幕顶端在窗口内部
        let y = screenTop - currentFrame.height + Self.windowTopExtension
        let proposed = NSRect(x: x, y: y, width: currentFrame.width, height: currentFrame.height)
        let fitted = islandState == .expanded
            ? Self.fittingExpandedFrame(proposed, screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
            : Self.safeFrame(proposed, screen: screen)
        setFrameDirect(fitted, on: screen)
    }

    func applySpaceBehavior() {
        let allSpaces = defaults.bool(forKey: "showOnAllSpaces")
        if allSpaces {
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        } else {
            collectionBehavior = [.fullScreenAuxiliary, .stationary]
        }
    }

    @objc private func activeSpaceDidChange(_ note: Notification) {
        refreshFullscreenVisibility()
    }

    @discardableResult
    func refreshFullscreenVisibility() -> Task<Void, Never>? {
        // 新的桌面检查或显式显示意图都会淘汰之前的异步结果。
        visibilityGeneration &+= 1
        let generation = visibilityGeneration
        // 切换应用期间不自动显示窗口
        guard !isTornDown, !isClosed, activityState.isSystemAwake,
              !isSwitchingApps, !isHiddenByIslandSwitch else { return nil }

        let hideInFullscreen = defaults.bool(forKey: "hideInFullscreen")
        guard hideInFullscreen else {
            // 不再自动显示窗口——窗口只在明确命令时显示
            return nil
        }
        // 主线程：提取所有 NSScreen 属性为值类型（CGRect, NSWindow.StyleMask）
        let mainScreenFrame = NSScreen.main?.frame
        let windowSnapshots: [(screenFrame: CGRect?, styleMask: NSWindow.StyleMask)] =
            NSApplication.shared.windows.map { ($0.screen?.frame, $0.styleMask) }
        let frontApp = NSWorkspace.shared.frontmostApplication

        let fullscreenProbe = fullscreenProbe

        return Task { [weak self] in
            let inFullscreen: Bool
            if let fullscreenProbe {
                inFullscreen = await fullscreenProbe()
            } else {
                inFullscreen = await Task.detached(priority: .userInitiated) {
                    Self.isScreenInFullscreenOffMain(
                        mainScreenFrame: mainScreenFrame,
                        windowSnapshots: windowSnapshots,
                        frontApp: frontApp
                    )
                }.value
            }
            guard let self else { return }
            guard self.visibilityGeneration == generation,
                  self.defaults.bool(forKey: "hideInFullscreen"),
                  !self.isSwitchingApps, !self.isHiddenByIslandSwitch else { return }
            if inFullscreen {
                self.pauseMouseTracking()
                self.orderOut(nil)
            } else if !self.isHiddenByUser {
                self.resumeMouseTracking()
                self.recoverOffscreenPosition()
                self.orderFrontRegardless()
            }
        }
    }

    /// 后台线程安全：仅使用值类型（CGRect），不引用 NSScreen 对象
    private nonisolated static func isScreenInFullscreenOffMain(
        mainScreenFrame: CGRect?,
        windowSnapshots: [(screenFrame: CGRect?, styleMask: NSWindow.StyleMask)],
        frontApp: NSRunningApplication?
    ) -> Bool {
        guard let mainScreenFrame else { return false }
        // 检查是否有全屏窗口在主屏幕上（通过 frame origin 判断同一屏幕）
        for (winFrame, styleMask) in windowSnapshots {
            if styleMask.contains(.fullScreen),
               let winFrame,
               winFrame.origin == mainScreenFrame.origin {
                return true
            }
        }
        // 检查前台应用窗口是否覆盖整个屏幕
        if let frontApp,
           frontApp.bundleIdentifier != Bundle.main.bundleIdentifier {
            let opts = CGWindowListOption([.optionOnScreenOnly, .excludeDesktopElements])
            guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
                return false
            }
            for info in list {
                if let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                   pid == frontApp.processIdentifier,
                   let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                   let w = bounds["Width"], let h = bounds["Height"],
                   w >= mainScreenFrame.width && h >= mainScreenFrame.height {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Frame Management

    func resizeToFit(contentWidth: CGFloat, contentHeight: CGFloat, display: Bool = true) {
        let normalizedContentHeight = max(contentHeight, Self.collapsedHitHeight)
        let padding = Self.padding(forContentHeight: normalizedContentHeight)
        let w = contentWidth + padding * 2
        // 向上延伸窗口，使屏幕顶端在窗口内部
        let h = normalizedContentHeight + padding + Self.windowTopExtension
        guard let screen = layoutScreen(recenterIfOffscreen: true) else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            setFrameDirect(Self.fallbackFrame(width: w, height: h, anchoredTo: frame),
                           on: nil, display: display)
            CATransaction.commit()
            return
        }
        let x: CGFloat
        if let cx = customX, cx.isFinite {
            x = max(screen.frame.origin.x,
                    min(cx - w / 2, screen.frame.origin.x + screen.frame.width - w))
        } else {
            x = screen.frame.origin.x + (screen.frame.width - w) / 2
        }
        let screenTop = screen.frame.origin.y + screen.frame.height - Self.islandTopOffset(for: screen)
        // 窗口向上延伸 windowTopExtension，使屏幕顶端在窗口内部
        let yComputed = screenTop - h + Self.windowTopExtension
        let proposed = NSRect(x: x, y: yComputed, width: w, height: h)
        let rect = islandState == .expanded
            ? Self.fittingExpandedFrame(proposed, screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
            : Self.safeFrame(proposed, screen: screen)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setFrameDirect(rect, on: screen, display: display)
        CATransaction.commit()
    }

    func resizeToFitCollapse(contentWidth: CGFloat, contentHeight: CGFloat) {
        let targetW = max(1, contentWidth.isFinite ? contentWidth : 180)
        // 向上延伸窗口
        let targetH = max(contentHeight, Self.collapsedHitHeight) + Self.windowTopExtension
        guard let screen = layoutScreen(recenterIfOffscreen: true) else {
            isDragging = false
            dragTracking = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            setFrameDirect(Self.fallbackFrame(width: targetW, height: targetH, anchoredTo: frame), on: nil)
            CATransaction.commit()
            return
        }
        let targetX: CGFloat
        if let cx = customX, cx.isFinite {
            targetX = max(screen.frame.origin.x,
                          min(cx - targetW / 2, screen.frame.origin.x + screen.frame.width - targetW))
        } else {
            targetX = screen.frame.origin.x + (screen.frame.width - targetW) / 2
        }
        let screenTop = screen.frame.origin.y + screen.frame.height - Self.islandTopOffset(for: screen)
        let targetY = screenTop - targetH + Self.windowTopExtension

        isDragging = false
        dragTracking = false

        let target = Self.safeFrame(
            NSRect(x: targetX, y: targetY, width: targetW, height: targetH),
            screen: screen
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setFrameDirect(target, on: screen)
        CATransaction.commit()
    }

    /// 屏幕坐标可能为负；按相对横向位置映射，不能缩放全局坐标。
    static func mappedCenterX(_ center: CGFloat, from source: CGRect, to target: CGRect) -> CGFloat {
        guard center.isFinite, source.width.isFinite, source.width > 0 else { return target.midX }
        guard source != target else { return center }
        let fraction = min(1, max(0, (center - source.minX) / source.width))
        return target.minX + fraction * target.width
    }

    /// 顶部仍贴屏幕边缘，横向和底部让开 Dock；跨屏时先限窗，再由内容重新测量。
    static func fittingExpandedFrame(_ proposed: CGRect, screenFrame: CGRect, visibleFrame: CGRect) -> CGRect {
        let width = min(max(1, proposed.width.isFinite ? proposed.width : 1), max(1, visibleFrame.width))
        let height = min(max(1, proposed.height.isFinite ? proposed.height : 1), max(1, visibleFrame.height))
        let preferredX = proposed.origin.x.isFinite ? proposed.origin.x : screenFrame.midX - width / 2
        let x = min(max(visibleFrame.minX, preferredX), visibleFrame.maxX - width)
        return CGRect(x: x, y: screenFrame.maxY + windowTopExtension - height, width: width, height: height)
    }

    private static func safeFrame(_ rect: NSRect, screen: NSScreen) -> NSRect {
        let sf = screen.frame
        let minW: CGFloat = 1
        let minH = collapsedHitHeight
        var w = rect.width
        var h = rect.height
        var x = rect.origin.x
        var y = rect.origin.y
        if !w.isFinite || w < minW { w = minW }
        if !h.isFinite || h < minH { h = minH }
        if !x.isFinite { x = sf.midX - w / 2 }
        if !y.isFinite { y = sf.maxY - h }
        w = min(w, max(minW, sf.width))
        h = min(h, max(minH, sf.height))
        x = max(sf.minX, min(x, sf.maxX - w))
        // 允许窗口向上延伸 windowTopExtension 像素（超出屏幕顶端）
        y = max(sf.minY, min(y, sf.maxY - h + Self.windowTopExtension))
        return NSRect(x: x, y: y, width: w, height: h)
    }

    private static func dockedFrame(on screen: NSScreen, width: CGFloat, height: CGFloat) -> NSRect {
        let x = screen.frame.origin.x + (screen.frame.width - width) / 2
        let y = screen.frame.origin.y + screen.frame.height - Self.islandTopOffset(for: screen) - height
        return NSRect(x: x, y: y, width: width, height: height)
    }

    /// 显示器列表暂时为空时，以窗口原来的顶部中点展开和收起。
    static func fallbackFrame(width: CGFloat, height: CGFloat, anchoredTo previous: NSRect? = nil) -> NSRect {
        let size = NSSize(width: width.isFinite ? max(1, width) : 1,
                          height: height.isFinite ? max(collapsedHitHeight, height) : collapsedHitHeight)
        guard let previous, previous.midX.isFinite, previous.maxY.isFinite else {
            return NSRect(origin: .zero, size: size)
        }
        return NSRect(x: previous.midX - size.width / 2, y: previous.maxY - size.height,
                      width: size.width, height: size.height)
    }

    static func bestScreen() -> NSScreen? {
        bestScreen(in: NSScreen.screens, at: NSEvent.mouseLocation)
    }

    private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey(rawValue: "NSScreenNumber")] as? CGDirectDisplayID
    }

    private static func bestScreen(in screens: [NSScreen], at point: NSPoint, preferredID: CGDirectDisplayID? = nil) -> NSScreen? {
        screens.first { $0.frame.contains(point) }
            ?? preferredID.flatMap { id in screens.first { displayID($0) == id } }
            ?? screens.first { displayID($0) == CGMainDisplayID() }
            ?? screens.first
    }

    private func layoutScreen(recenterIfOffscreen: Bool = false) -> NSScreen? {
        // 每次从当前显示器清单取几何，同一 display ID 在重新排列后也可能改变坐标。
        let screens = NSScreen.screens
        let target = Self.bestScreen(in: screens, at: pointerLocation(), preferredID: lastActiveScreenID)
        if recenterIfOffscreen, target != nil, !intersectsScreen(in: screens) { customX = nil }
        lastActiveScreenID = target.flatMap(Self.displayID)
        return target
    }

    static func screenHasPhysicalNotch(_ screen: NSScreen) -> Bool {
        if #available(macOS 14.0, *) {
            return screen.safeAreaInsets.top > 0
        }
        return false
    }

    @objc private func screenDidChange(_ note: Notification) {
        stopInteractivePreviewForContextChange(note)
        let screens = NSScreen.screens
        let currentScreen = lastActiveScreenID.flatMap { id in
            screens.first { Self.displayID($0) == id }
        }
        guard let updated = currentScreen ?? Self.bestScreen(in: screens, at: pointerLocation()) else {
            lastActiveScreenID = nil
            return
        }
        repositionOnScreen(updated, recenter: !intersectsScreen(in: screens))
    }

    private static func padding(forContentHeight contentHeight: CGFloat) -> CGFloat {
        contentHeight <= collapsedHitHeight + 0.5 ? 0 : expandedPadding
    }

    // MARK: - Drag

    override func sendEvent(_ event: NSEvent) {
        // 展开后的拖选和拖放属于内容控件，不能被药丸拖窗手势抢走。
        guard islandState == .collapsed else {
            dragTracking = false
            isDragging = false
            if event.type == .scrollWheel { scrollExpandGesture.suppressUntilNextGesture() }
            super.sendEvent(event)
            return
        }
        switch event.type {
        case .leftMouseDown:
            dragStartMouseX = pointerLocation().x
            dragStartWindowX = frame.origin.x
            dragTracking = true
            isDragging = false
            super.sendEvent(event)

        case .leftMouseDragged where dragTracking:
            let currentX = pointerLocation().x
            let dx = currentX - dragStartMouseX
            if !isDragging && abs(dx) > 4 {
                isDragging = true
            }
            if isDragging {
                guard let screen = layoutScreen() else {
                    super.sendEvent(event)
                    return
                }
                let newX = max(screen.frame.origin.x,
                               min(dragStartWindowX + dx,
                                   screen.frame.origin.x + screen.frame.width - frame.width))
                let topY = screen.frame.origin.y + screen.frame.height - Self.islandTopOffset(for: screen) - frame.height + Self.windowTopExtension
                setFrameDirect(NSRect(x: newX, y: topY, width: frame.width, height: frame.height), on: screen)
            } else {
                super.sendEvent(event)
            }

        case .leftMouseUp where dragTracking:
            dragTracking = false
            if isDragging {
                customX = frame.origin.x + frame.width / 2
                isDragging = false
            } else {
                super.sendEvent(event)
            }

        case .scrollWheel:
            if handleIslandScroll(event, deliveredToWindow: true) { return }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    private func setFrameDirect(_ rect: NSRect, on screen: NSScreen?, display: Bool = true) {
        let normalizedRect = NSRect(
            x: rect.origin.x,
            y: rect.origin.y,
            width: rect.width,
            height: max(rect.height, Self.collapsedHitHeight)
        )
        let normalized: NSRect
        if let screen {
            normalized = Self.safeFrame(
                normalizedRect,
                screen: screen
            )
        } else {
            normalized = normalizedRect
        }
        super.setFrame(normalized, display: display)
    }

    // MARK: - Window Properties

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let handler = keyEquivalentHandler, handler(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

// MARK: - FlippedView

private class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}


extension Notification.Name {
    static let xnookDidFinishInteractivePreview = Notification.Name("xnookDidFinishInteractivePreview")
}
