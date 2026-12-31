import Foundation

/// 轻量级纯代码本地化，支持中文/英文。
/// 语言检测：Locale.preferredLanguages + UserDefaults["appLanguage"] 手动覆盖。
enum L10n {
    // MARK: - 可用语言

    static let availableLanguages: [(code: String, name: String)] = [
        ("auto", "Auto"),
        ("zh", "中文"),
        ("en", "English"),
    ]

    static var currentLanguageName: String {
        availableLanguages.first { $0.code == effectiveLanguage }?.name ?? "English"
    }

    // MARK: - 语言检测

    static var effectiveLanguage: String {
        if let manual = UserDefaults.standard.string(forKey: "appLanguage"),
           manual != "auto",
           availableLanguages.contains(where: { $0.code == manual }) {
            return manual
        }
        guard let lang = Locale.preferredLanguages.first else { return "en" }
        return lang.hasPrefix("zh") ? "zh" : "en"
    }

    static var isChinese: Bool { effectiveLanguage == "zh" }

    // MARK: - Helper

    static func localized(zh: String, en: String) -> String {
        effectiveLanguage == "zh" ? zh : en
    }

    // MARK: - 通用

    static var ready: String { localized(zh: "就绪", en: "Ready") }
    static var quit: String { localized(zh: "退出", en: "Quit") }
    static var preferences: String { localized(zh: "设置…", en: "Preferences…") }
    static var back: String { localized(zh: "返回", en: "Back") }
    static var save: String { localized(zh: "保存", en: "Save") }
    static var open: String { localized(zh: "打开", en: "Open") }
    static var version: String { localized(zh: "版本", en: "Version") }
    static var github: String { localized(zh: "GitHub", en: "GitHub") }
    static var statusLabel: String { localized(zh: "状态", en: "Status") }
    static var disabled: String { localized(zh: "已禁用", en: "Disabled") }

    // MARK: - 菜单栏

    static var showXNook: String { localized(zh: "显示 X Nook", en: "Show X Nook") }
    static var xnookSettings: String { localized(zh: "X Nook 设置", en: "X Nook Settings") }

    // MARK: - 设置面板标签

    static var general: String { localized(zh: "通用", en: "General") }
    static var display: String { localized(zh: "显示", en: "Display") }
    static var integration: String { localized(zh: "联动", en: "Integration") }
    static var about: String { localized(zh: "关于", en: "About") }

    // MARK: - 设置分组标题

    static var sectionStartup: String { localized(zh: "启动与行为", en: "Startup & Behavior") }
    static var sectionInteraction: String { localized(zh: "交互", en: "Interaction") }
    static var sectionIslandSize: String { localized(zh: "灵动岛尺寸", en: "Island Size") }
    static var sectionPanelSize: String { localized(zh: "面板尺寸", en: "Panel Size") }
    static var sectionNookFlow: String { localized(zh: "NookFlow", en: "NookFlow") }
    static var sectionWidgets: String { localized(zh: "Widget 选择", en: "Widgets") }
    static var sectionAppearance: String { localized(zh: "外观", en: "Appearance") }
    static var sectionAccessibility: String { localized(zh: "辅助功能", en: "Accessibility") }
    static var sectionMacPrivacy: String { localized(zh: "权限与系统设置", en: "Permissions & System Settings") }
    static var sectionQuietHours: String { localized(zh: "静音时段", en: "Quiet Hours") }
    static var sectionCalendarReminders: String { localized(zh: "日历提醒音", en: "Calendar Reminder Sound") }
    static var sectionSwitching: String { localized(zh: "灵动岛切换", en: "Island Switching") }
    static var sectionCompanionIsland: String { localized(zh: "对方灵动岛", en: "Companion Island") }
    static var sectionUpdates: String { localized(zh: "更新", en: "Updates") }
    static var sectionCredits: String { localized(zh: "致谢", en: "Credits") }

    // MARK: - 设置项标签

    static var launchAtLogin: String { localized(zh: "开机自启动", en: "Launch at login") }
    static var launchAtLoginDesc: String { localized(
        zh: "登录时自动启动 X Nook。",
        en: "Automatically start X Nook when you log in.") }

    static var showOnAllSpaces: String { localized(zh: "所有桌面空间可见", en: "Show on all Spaces") }
    static var showOnAllSpacesDesc: String { localized(
        zh: "灵动岛在所有桌面空间中保持可见。",
        en: "Keep the island visible across all desktop spaces.") }

    static var hideInFullscreen: String { localized(zh: "全屏时隐藏", en: "Hide in full screen") }
    static var hideInFullscreenDesc: String { localized(
        zh: "应用进入全屏时隐藏灵动岛。",
        en: "Hide the island when an app enters full screen.") }

    static var hoverToExpand: String { localized(zh: "悬停展开", en: "Hover to expand") }
    static var hoverToExpandDesc: String { localized(
        zh: "鼠标悬停在灵动岛上时展开面板。",
        en: "Expand the panel when hovering over the island.") }

    static var scrollDownToExpand: String { localized(zh: "双指下滑展开", en: "Scroll down to expand") }
    static var scrollDownToExpandDesc: String { localized(
        zh: "在药丸上双指下滑展开面板。",
        en: "Two-finger scroll down on the pill to expand the panel.") }

    static var expandedInactivityHide: String { localized(zh: "无操作隐藏", en: "Expanded inactivity hide") }
    static var expandedInactivityHideDesc: String { localized(
        zh: "展开后无操作自动隐藏面板（0 = 禁用）。",
        en: "Hide the expanded panel after inactivity (0 = disabled).") }

    static var hoverExitCollapseDelay: String { localized(zh: "移出收起延迟", en: "Hover exit collapse delay") }
    static var hoverExitCollapseDelayDesc: String { localized(
        zh: "鼠标移出面板后延迟收起的时间。",
        en: "Delay before collapsing when mouse leaves the panel.") }

    static var enableSwipeSwitch: String { localized(zh: "启用双指横滑切换", en: "Enable two-finger swipe switching") }
    static var enableSwipeSwitchDesc: String { localized(
        zh: "在收起的岛上双指横滑，预览并排连接的两款岛；松手切换，短滑回弹。对方未运行或暂不能预览时，松手后再显示。",
        en: "Swipe with two fingers on the collapsed island to reveal the other island alongside it. Release to switch, or release a short swipe to return. If a preview is unavailable, the other app opens after release.") }

    static var switchSensitivity: String { localized(zh: "切换灵敏度", en: "Switch sensitivity") }
    static var switchSensitivityDesc: String { localized(
        zh: "调整横滑切换所需的水平位移与方向判定强度。",
        en: "Adjust how much horizontal movement is required before a swipe switch is triggered.") }

    static var startupDisplay: String { localized(zh: "启动时显示", en: "Show on launch") }
    static var startupDisplayDesc: String { localized(
        zh: "控制冷启动后默认显示哪个灵动岛；“上次使用”会记住最近一次显示的应用。",
        en: "Choose which island appears after a cold launch. “Last used” remembers the app that was shown most recently.") }

    static var startupLastUsed: String { localized(zh: "上次使用", en: "Last used") }
    static var sensitivityLow: String { localized(zh: "低", en: "Low") }
    static var sensitivityMedium: String { localized(zh: "中", en: "Medium") }
    static var sensitivityHigh: String { localized(zh: "高", en: "High") }

    static var counterpartInstalled: String { localized(zh: "应用安装状态", en: "App installation") }
    static var counterpartInstalledDesc: String { localized(
        zh: "检查对方灵动岛应用是否已安装在当前 Mac 上。",
        en: "Check whether the other island app is installed on this Mac.") }

    static var counterpartProtocol: String { localized(zh: "协议状态", en: "Protocol status") }
    static var counterpartProtocolDesc: String { localized(
        zh: "检查切换使用的 URL Scheme 是否仍由对方灵动岛正确处理。",
        en: "Check whether the URL scheme used for switching is still handled by the other island app.") }

    static var testSwitch: String { localized(zh: "立即切换测试", en: "Switch test") }
    static var testSwitchDesc: String { localized(
        zh: "立即请求切换到对方灵动岛，用来验证联动配置与显示接管是否正常。",
        en: "Immediately switch to the other island app to verify the integration settings and takeover flow.") }
    static var testSwitchButton: String { localized(zh: "切换到对方", en: "Switch now") }

    static var statusInstalled: String { localized(zh: "已安装", en: "Installed") }
    static var statusMissing: String { localized(zh: "未安装", en: "Missing") }
    static var statusRunning: String { localized(zh: "运行中", en: "Running") }
    static var statusStopped: String { localized(zh: "未运行", en: "Stopped") }
    static var statusReady: String { localized(zh: "协议正常", en: "Ready") }
    static var statusMisconfigured: String { localized(zh: "协议异常", en: "Misconfigured") }

    static var panelWidth: String { localized(zh: "面板宽度", en: "Panel width") }
    static var panelWidthDesc: String { localized(
        zh: "展开面板的宽度（单位：点）；开启自动调整宽度时作为宽度上限。",
        en: "Expanded panel width in points; used as the maximum when automatic width fitting is on.") }

    static var panelAutoSize: String { localized(zh: "自动调整宽度", en: "Fit panel width") }
    static var panelAutoSizeDesc: String { localized(
        zh: "少量组件和媒体详情自动收窄；关闭后使用设置的宽度。展开高度由下方的高度模式单独控制。",
        en: "Narrow the panel for fewer widgets or media details. When off, use the configured width. Height is controlled separately below.") }

    static var panelBaseHeight: String { localized(zh: "高度上限", en: "Height limit") }
    static var panelBaseHeightDesc: String { localized(
        zh: "选择“自定义高度上限”后生效。它限制窗口最高能展开多高，不会给较少内容补空白；超出上限时滚动查看。",
        en: "Applies in Custom limit mode. This caps the expanded height without adding blank space to shorter content; longer content scrolls.") }

    static var nookFlowHistoryDisplayLimit: String { localized(zh: "最近任务显示条数", en: "Recent tasks shown") }
    static var nookFlowHistoryDisplayLimitDesc: String { localized(
        zh: "设置最近任务的显示上限（1–5 条）；较小组件会减少条数，完整记录可在“查看全部”中打开。",
        en: "Set the recent-task limit (1–5). Smaller modules show fewer rows; all records remain available in View All.") }
    static var showNookFlowHistory: String { localized(zh: "显示最近任务", en: "Show recent tasks") }
    static var showNookFlowHistoryDesc: String { localized(
        zh: "在展开面板中显示已完成的最近任务。",
        en: "Show completed recent tasks in the expanded panel.") }
    static func nookFlowHistoryDisplayCount(_ count: Int) -> String {
        localized(zh: "\(count) 条", en: "\(count) items")
    }

    static var reduceMotion: String { localized(zh: "减弱动画", en: "Reduce motion") }
    static var reduceMotionDesc: String { localized(
        zh: "禁用展开/收起的弹簧动画与两个岛之间的淡入淡出。",
        en: "Disable expand/collapse springs and fades when switching between islands.") }

    static var appearanceDark: String { localized(zh: "深色", en: "Dark") }
    static var appearanceLight: String { localized(zh: "浅色", en: "Light") }
    static var appearanceSystem: String { localized(zh: "系统", en: "System") }

    static var applicationAppearance: String { localized(zh: "应用外观", en: "App appearance") }
    static var islandBackgroundStyle: String { localized(zh: "岛的背景", en: "Island background") }
    static var islandBackgroundStyleDesc: String { localized(
        zh: "可独立选择纯黑、浅色或液态玻璃；不会改变设置窗口的外观。",
        en: "Choose black, light or Liquid Glass independently of the settings window.") }
    static var backgroundSolid: String { localized(zh: "跟随外观", en: "Match app") }
    static var backgroundBlack: String { localized(zh: "纯黑", en: "Pure black") }
    static var backgroundGlass: String { localized(zh: "液态玻璃", en: "Liquid Glass") }
    static var backgroundFollowDescription: String { localized(
        zh: "跟随应用外观：深色时使用纯黑底色，浅色时使用浅色底色。",
        en: "Follows app appearance: a black surface in dark mode and a light surface in light mode.") }
    static var backgroundBlackDescription: String { localized(
        zh: "固定纯黑底色，模块使用深灰区分层次；不受应用外观影响。",
        en: "A fixed black surface with dark gray modules, independent of app appearance.") }
    static var backgroundLightDescription: String { localized(
        zh: "固定浅色底色与深色文字，不受应用外观影响。",
        en: "A fixed light surface with dark text, independent of app appearance.") }
    static var glassEnabled: String { localized(
        zh: "液态玻璃已启用，搭配清晰的浅色文字；下方可调节深浅。",
        en: "Liquid Glass is enabled with light text. Adjust its darkness below.") }
    static var glassUnsupported: String { localized(
        zh: "当前环境不支持液态玻璃（需要 macOS 26 或更新版本），暂用纯黑背景。",
        en: "Liquid Glass is unavailable here (macOS 26 or later is required). Using a black surface.") }
    static var glassReducedTransparency: String { localized(
        zh: "系统已开启“减少透明度”，当前使用纯黑背景；关闭后自动恢复液态玻璃。",
        en: "Reduce Transparency is on, so a black surface is used. Liquid Glass returns when it is turned off.") }
    static var islandGlassDepth: String { localized(zh: "玻璃深浅", en: "Glass darkness") }
    static var islandGlassDepthDesc: String { localized(
        zh: "数值越大，黑色背衬越深；范围 50–100%，兼顾文字清晰度。",
        en: "Higher values darken the black backing. The 50–100% range keeps text readable.") }

    static var jellyIntensity: String { localized(zh: "果冻动画强度", en: "Jelly animation intensity") }
    static var jellyIntensityDesc: String { localized(
        zh: "鼠标进入灵动岛时的弹跳动画强度。",
        en: "Intensity of the bounce animation when cursor enters the pill.") }

    static var jellyWeak: String { localized(zh: "弱", en: "Weak") }
    static var jellyMedium: String { localized(zh: "中", en: "Medium") }
    static var jellyStrong: String { localized(zh: "强", en: "Strong") }

    static var macPrivacyIntro: String { localized(
        zh: "如果媒体控制、日历显示或开机启动没有按预期工作，可以直接打开对应的系统设置页。",
        en: "If media control, calendar access, or launch at login is not behaving as expected, jump straight to the matching System Settings page.") }
    static var openPrivacySecurityButton: String { localized(zh: "隐私与安全性", en: "Privacy & Security") }
    static var openCalendarsButton: String { localized(zh: "日历权限", en: "Calendars") }
    static var openAutomationButton: String { localized(zh: "自动化权限", en: "Automation") }
    static var openAccessibilityButton: String { localized(zh: "辅助功能权限", en: "Accessibility") }
    static var openLoginItemsButton: String { localized(zh: "登录项", en: "Login Items") }

    static var enableQuietHours: String { localized(zh: "启用静音时段", en: "Enable quiet hours") }
    static var enableQuietHoursDesc: String { localized(
        zh: "在指定时间段内静音日历提醒音；不会影响媒体播放。",
        en: "Mute calendar reminder sounds during the selected time range. Media playback is unaffected.") }
    static var fromTime: String { localized(zh: "开始时间", en: "From") }
    static var fromTimeDesc: String { localized(
        zh: "静音时段的起始时间。",
        en: "Start time for quiet hours.") }
    static var toTime: String { localized(zh: "结束时间", en: "To") }
    static var toTimeDesc: String { localized(
        zh: "静音时段的结束时间；支持跨午夜。",
        en: "End time for quiet hours. Overnight ranges are supported.") }
    static var quietHoursActive: String { localized(zh: "当前处于静音时段", en: "Quiet hours are active right now") }
    static var quietHoursInactive: String { localized(zh: "当前不在静音时段", en: "Outside quiet hours") }

    static var enableCalendarReminderSound: String { localized(zh: "启用日历提醒音", en: "Enable calendar reminder sound") }
    static var enableCalendarReminderSoundDesc: String { localized(
        zh: "在即将开始的日历事件进入提醒窗口时播放系统提示音。",
        en: "Play a system sound when an upcoming calendar event enters the reminder window.") }
    static var calendarReminderLeadTime: String { localized(zh: "提前提醒时间", en: "Reminder lead time") }
    static var calendarReminderLeadTimeDesc: String { localized(
        zh: "事件开始前多久播放提醒音。",
        en: "How long before an event starts the reminder sound should play.") }
    static var calendarReminderSoundName: String { localized(zh: "提醒音", en: "Reminder sound") }
    static var calendarReminderSoundNameDesc: String { localized(
        zh: "选择提醒日历事件时使用的系统提示音。",
        en: "Choose the system sound used for calendar reminders.") }
    static var testReminderSound: String { localized(zh: "测试提醒音", en: "Test reminder sound") }
    static var testReminderSoundDesc: String { localized(
        zh: "立即播放一次当前选中的提醒音，便于确认效果。",
        en: "Play the currently selected reminder sound right away so you can confirm how it feels.") }
    static var playTestSound: String { localized(zh: "播放测试音", en: "Play Test Sound") }

    static var latestRelease: String { localized(zh: "最新版本", en: "Latest release") }
    static var lastChecked: String { localized(zh: "上次检查", en: "Last checked") }
    static var checkForUpdates: String { localized(zh: "检查更新", en: "Check for updates") }
    static var checkForUpdatesDesc: String { localized(
        zh: "从 GitHub 查询 X Nook 的最新发布版本。",
        en: "Query GitHub for the latest X Nook release.") }
    static var autoCheckForUpdates: String { localized(zh: "自动检查更新", en: "Auto check for updates") }
    static var autoCheckForUpdatesDesc: String { localized(
        zh: "启动应用时自动检查是否有新版本。",
        en: automaticallyCheckForUpdatesDescription) }
    private static var automaticallyCheckForUpdatesDescription: String {
        localized(zh: "启动应用时自动检查是否有新版本。", en: "Automatically check for new versions when the app starts.")
    }
    static var autoDownloadUpdates: String { localized(zh: "自动下载更新", en: "Auto download updates") }
    static var autoDownloadUpdatesDesc: String { localized(
        zh: "默认开。发现新版后在后台下载并完成校验，不打断当前使用。",
        en: "On by default. Downloads and verifies updates in the background without interrupting you.") }
    static var autoInstallUpdates: String { localized(zh: "自动安装更新", en: "Auto install updates") }
    static var autoInstallUpdatesDesc: String { localized(
        zh: "默认关。仅在小岛收起且无编辑中笔记时自动安装并重启。",
        en: "Off by default. Installs and restarts only when the island is collapsed and no notes are being edited.") }
    static var restartAndUpdate: String { localized(zh: "重启并更新", en: "Restart & Update") }
    static func updateStatusReady(_ version: String) -> String {
        localized(zh: "\(version) 已就绪", en: "\(version) ready to install")
    }
    static var updateReadyDetail: String { localized(
        zh: "更新包已下载并通过校验。点上方按钮即可重启安装（保留配置与笔记）。",
        en: "The update is downloaded and verified. Click above to restart and install while keeping settings and notes.") }
    static var openLatestRelease: String { localized(zh: "打开发布页", en: "Open release page") }
    static var openLatestReleaseDesc: String { localized(
        zh: "在浏览器中打开最新发布页，下载或查看更新说明。",
        en: "Open the latest release page in your browser to download the update or read the notes.") }
    static var notCheckedYet: String { localized(zh: "尚未检查", en: "Not checked yet") }
    static var updateStatusIdle: String { localized(zh: "尚未开始", en: "Idle") }
    static var updateStatusChecking: String { localized(zh: "检查中", en: "Checking") }
    static var updateStatusUpToDate: String { localized(zh: "已是最新", en: "Up to date") }
    static var updateStatusFailed: String { localized(zh: "检查失败", en: "Failed") }
    static var updateCheckFailed: String { localized(
        zh: "未能获取正式版信息，请重试或打开 GitHub 发布页。",
        en: "Could not load release information. Retry or open GitHub Releases.") }
    static var checkForUpdatesButtonChecking: String { localized(zh: "检查中…", en: "Checking...") }
    static func updateStatusAvailable(_ version: String) -> String {
        localized(zh: "发现新版本 \(version)", en: "Version \(version) available")
    }
    static func malformedReleaseVersion(_ version: String) -> String {
        localized(zh: "发布版本号格式无效：\(version)", en: "Malformed release version: \(version)")
    }
    static var installUpdate: String { localized(zh: "下载并安装", en: "Download and Install") }
    static var installUpdateDesc: String { localized(
        zh: "校验后备份旧版，安装完成后自动重启 X Nook。",
        en: "X Nook verifies the update, backs up the current app and restarts.") }
    static var updateInstallingDetail: String {
        localized(zh: "正在下载并安装更新，请勿关闭应用。", en: "Downloading and installing update. Please do not close the app.")
    }
    static func minutesBefore(_ minutes: Int) -> String {
        localized(zh: "提前 \(minutes) 分钟", en: "\(minutes) min before")
    }

    // MARK: - 灵动岛尺寸

    static var sectionIslandSizeWithLyrics: String { localized(zh: "歌词灵动岛尺寸", en: "Island Size (Lyrics)") }

    static var islandWidth: String { localized(zh: "岛宽度", en: "Island width") }
    static var islandWidthDesc: String { localized(
        zh: "收起状态下灵动岛的宽度（单位：点）。",
        en: "Width of the collapsed island in points.") }

    static var islandHeight: String { localized(zh: "岛高度", en: "Island height") }
    static var islandHeightDesc: String { localized(
        zh: "收起状态下灵动岛的高度（单位：点）。",
        en: "Height of the collapsed island in points.") }

    static var islandWidthWithLyrics: String { localized(zh: "歌词岛宽度", en: "Island width (lyrics)") }
    static var islandWidthWithLyricsDesc: String { localized(
        zh: "开启歌词时灵动岛的宽度（单位：点）。",
        en: "Width of the collapsed island when lyrics are enabled (in points).") }

    static var islandHeightWithLyrics: String { localized(zh: "歌词岛高度", en: "Island height (lyrics)") }
    static var islandHeightWithLyricsDesc: String { localized(
        zh: "开启歌词时灵动岛的高度（单位：点）。",
        en: "Height of the collapsed island when lyrics are enabled (in points).") }

    // MARK: - 设置界面

    static var language: String { localized(zh: "语言", en: "Language") }
    static var languageDesc: String { localized(
        zh: "切换界面显示语言，修改后需重启应用。",
        en: "Switch the display language. Restart required after change.") }
    static var inspiredBy: String { localized(zh: "灵感来源", en: "Inspired by") }

    // MARK: - Widget 标签

    static var widgetMedia: String { localized(zh: "媒体", en: "Media") }
    static var widgetCalendar: String { localized(zh: "日历", en: "Calendar") }
    static var widgetNotes: String { localized(zh: "笔记", en: "Notes") }
    static var widgetTray: String { localized(zh: "文件托盘", en: "Tray") }

    // MARK: - Media Widget

    static var noTrack: String { localized(zh: "无曲目", en: "No Track") }
    static var unknownArtist: String { localized(zh: "未知艺术家", en: "Unknown Artist") }

    // MARK: - Ticker Line

    static var showTickerLine: String { localized(zh: "显示曲目信息", en: "Show track info") }
    static var showTickerLineDesc: String { localized(
        zh: "在收起状态的灵动岛下方显示当前播放的曲目信息。",
        en: "Show current track info below the collapsed island pill.") }

    static var showLyrics: String { localized(zh: "显示歌词", en: "Show lyrics") }
    static var showLyricsDesc: String { localized(
        zh: "在曲目信息中显示实时歌词（需歌曲支持）。",
        en: "Show real-time lyrics in the track info line (requires song support).") }

    static var tickerSpeed: String { localized(zh: "滚动速度", en: "Scroll speed") }
    static var tickerSpeedDesc: String { localized(
        zh: "曲目信息文字的滚动速度（单位：点/秒）。",
        en: "Scrolling speed of the track info text in points per second.") }

    static var nowPlaying: String { localized(zh: "正在播放", en: "Now Playing") }

    static var sectionTicker: String { localized(zh: "曲目信息", en: "Track Info") }

    static var mediaSource: String { localized(zh: "媒体来源", en: "Media Source") }
    static var mediaSourceDesc: String { localized(
        zh: "自动跟随系统当前播放的应用；锁定后只显示并控制指定应用。锁定 QQ 音乐等无脚本接口的应用时，需先让它成为系统正在播放的来源。",
        en: "Follow the system's current player automatically, or lock display and controls to one app. Apps without a scripting interface (e.g. QQ Music) must be the active Now Playing source to appear.") }
    static var mediaSourceAuto: String { localized(zh: "自动（当前播放）", en: "Auto (Now Playing)") }
    static var mediaSourceCustom: String { localized(zh: "自定义 Bundle ID…", en: "Custom Bundle ID…") }
    static var mediaSourceCustomDesc: String { localized(
        zh: "输入目标应用的 Bundle ID，例如 com.example.player。",
        en: "Enter the target app's bundle identifier, e.g. com.example.player.") }
    static func waitingForSource(_ name: String) -> String {
        localized(zh: "等待 \(name) 播放", en: "Waiting for \(name)")
    }

    // MARK: - Live Captions

    static var sectionLiveCaptions: String { localized(zh: "实时字幕", en: "Live Captions") }
    static var showLiveCaptions: String { localized(zh: "显示实时字幕", en: "Show live captions") }
    static var showLiveCaptionsDesc: String { localized(
        zh: "捕获系统正在播放的声音并在灵动岛下方显示转写文字。需要「屏幕与系统音频录制」与「语音识别」授权，识别在本机完成；首次授权后需重启应用才生效。",
        en: "Transcribe whatever the system is playing and show it below the island pill. Requires Screen & System Audio Recording and Speech Recognition permission; recognition runs on device. Restart the app after granting Screen Recording.") }
    static var captionScreenPermissionGranted: String { localized(zh: "屏幕与系统音频录制已授权", en: "Screen & System Audio granted") }
    static var captionScreenPermissionMissing: String { localized(zh: "屏幕与系统音频录制未授权", en: "Screen & System Audio missing") }
    static var captionScreenPermissionNeedsRestart: String { localized(zh: "屏幕与系统音频录制已授权，需重启生效", en: "Screen & System Audio granted, restart to apply") }
    static var captionSpeechPermissionGranted: String { localized(zh: "语音识别已授权", en: "Speech Recognition granted") }
    static var captionSpeechPermissionMissing: String { localized(zh: "语音识别被拒绝", en: "Speech Recognition denied") }
    static var captionSpeechPermissionUndetermined: String { localized(zh: "语音识别待授权", en: "Speech Recognition not requested") }
    static var captionOpenScreenRecording: String { localized(zh: "屏幕录制设置", en: "Screen Recording") }
    static var captionOpenSpeechRecognition: String { localized(zh: "语音识别设置", en: "Speech Recognition") }
    static var captionStarting: String { localized(zh: "正在启动字幕…", en: "Starting captions…") }
    static var captionRunning: String { localized(zh: "字幕运行中", en: "Captions running") }
    static var captionIdle: String { localized(zh: "字幕未运行", en: "Captions idle") }
    static var captionChainLength: String { localized(zh: "链长", en: "Chain length") }
    static var captionCertificates: String { localized(zh: "证书", en: "Certificates") }
    static var captionLevel: String { localized(zh: "等级", en: "Level") }
    static var captionFrameText: String { localized(zh: "画面", en: "Frames") }
    static var captionSkipped: String { localized(zh: "跳过", en: "skipped") }
    static var captionBudget: String { localized(zh: "首帧预算", en: "First-line budget") }
    static var captionBudgetDesc: String { localized(
        zh: "一条字幕最多允许多少延迟。调小会把更耗时的来源裁出链路（延迟更稳、来源更少），调大则允许多来源并行。改动在下一次启用字幕时生效。",
        en: "Upper bound on how late a caption line may appear. Smaller values drop the more expensive sources from the chain (tighter latency, fewer sources); larger values let more sources run. Takes effect next time captions start.") }
    static var refreshStatus: String { localized(zh: "刷新状态", en: "Refresh") }

    static var captionSpeechEngine: String {
        localized(zh: "语音引擎", en: "Speech engine")
    }
    static var captionSpeechEngineDesc: String {
        localized(
            zh: "「多语言并行」需要 macOS 26 及以上并已下载语言模型：中英两路同时识别，按文本脚本择优，且没有会话时长上限。切换后在下次开启字幕时生效；系统不满足条件时自动回落。",
            en: "\"Multilingual\" requires macOS 26 or later with language models installed: Chinese and English run in parallel and the better script wins, with no session length limit. Applies next time captions start; falls back automatically when unsupported.")
    }

    static var captionRecognitionLanguage: String {
        localized(zh: "识别语言", en: "Recognition language")
    }

    static var captionRecognitionLanguageDesc: String {
        localized(
            zh: "语音识别使用的语言。「自动」会按歌词或已出字幕判断内容语种，看不出时用系统语言；中英混排偏向中文。改动在下一个识别会话生效，通常几秒内。",
            en: "Language used for speech recognition. \"Automatic\" infers the content language from lyrics or recent caption lines and falls back to the system language; mixed Chinese/English leans Chinese. Applies from the next recognition session, usually within seconds.")
    }

    static var captionSourcePreference: String {
        localized(zh: "字幕来源", en: "Caption source")
    }

    static var captionSourcePreferenceDesc: String {
        localized(
            zh: "决定哪几路证据参与字幕。音乐与视频同时出声时，「优先视频画面」会忽略正在播放歌曲的歌词，「优先音乐歌词」则不读画面。暂停播放时歌词自动撤出，不占用字幕。",
            en: "Which evidence sources feed the captions. When music and video play at the same time, \"Prefer on-screen text\" ignores the track's lyrics, while \"Prefer lyrics\" skips screen OCR. Lyrics are dropped automatically when playback pauses.")
    }

    static var pretranscriptTitle: String {
        localized(zh: "本地视频预转写", en: "Pre-transcribe local video")
    }

    static var pretranscriptDesc: String {
        localized(
            zh: "用 QuickTime 播放本地文件时，提前读取播放位置之后的音频并转写，字幕可领先声音，不再有识别延迟。首次开启需要允许控制 QuickTime；浏览器里的视频不适用。",
            en: "When playing a local file in QuickTime, audio ahead of the playhead is transcribed in advance, so captions arrive on time with no recognition delay. Requires permission to control QuickTime; browser video does not benefit.")
    }

    // MARK: - Custom GIF

    static var customGif: String { localized(zh: "自定义 GIF", en: "Custom GIF") }
    static var customGifDesc: String { localized(
        zh: "选择一个 GIF 文件作为药丸右侧的动画。未选择时使用默认音频波形。",
        en: "Choose a GIF file for the pill animation. Uses default audio visualizer when none selected.") }
    static var chooseGif: String { localized(zh: "选择 GIF", en: "Choose GIF") }
    static var clearGif: String { localized(zh: "清除", en: "Clear") }

    // MARK: - Calendar Widget

    static var monthSuffix: String { localized(zh: "月", en: "") }
    static var upcomingEvents: String { localized(zh: "即将到来的日程", en: "Upcoming Events") }
    static var calendarAccessRequired: String { localized(zh: "需要日历访问权限", en: "Calendar access required") }
    static var noUpcomingEvents: String { localized(zh: "无即将到来的日程", en: "No upcoming events") }
    static var untitled: String { localized(zh: "无标题", en: "Untitled") }

    // MARK: - Notes Widget

    static var noNotes: String { localized(zh: "无笔记", en: "No notes") }
    static var markdown: String { localized(zh: "Markdown", en: "Markdown") }
    static var plainText: String { localized(zh: "纯文本", en: "Plain Text") }
    static var notesReadFailed: String { localized(
        zh: "无法读取笔记，原文件未修改。可重试读取，或保留原件副本后恢复使用。",
        en: "Notes could not be read. The original file is unchanged. Retry reading or keep a backup and recover.") }
    static var notesSaveFailed: String { localized(
        zh: "笔记保存失败，编辑内容仍保留在内存中。请重试保存后再退出应用。",
        en: "Notes could not be saved. Your edits remain in memory. Retry saving before quitting.") }
    static var notesRecoveryFailed: String { localized(
        zh: "无法备份原笔记文件，恢复已停止，原文件未修改。",
        en: "The original notes could not be backed up. Recovery stopped without changing the original file.") }
    static var notesStorageWarning: String { localized(zh: "笔记存储异常", en: "Notes storage issue") }
    static var notesQuitWithoutSaving: String { localized(zh: "不保存并退出", en: "Quit Without Saving") }
    static var notesRetry: String { localized(zh: "重试", en: "Retry") }
    static var notesRecover: String { localized(zh: "保留原件并恢复", en: "Keep Original and Recover") }
    static var notesShowBackup: String { localized(zh: "查看原件副本", en: "Show Original Backup") }
    static var notesRecovered: String { localized(
        zh: "笔记存储已恢复，原文件副本已保留，可在 Finder 中查看。",
        en: "Notes storage is available again. A backup of the original file is available in Finder.") }
    static var notesStorageReset: String { localized(
        zh: "原笔记文件无法解析，已保留副本并从空列表重新开始。请从副本手动找回笔记。",
        en: "The original notes file could not be parsed. A backup was kept and the list restarted empty. Restore your notes manually from the backup.") }

    // MARK: - Tray Widget

    static var dropFilesHere: String { localized(zh: "将文件拖放到此处", en: "Drop files here") }

    static func fileCount(_ count: Int) -> String {
        localized(zh: "\(count) 个文件", en: count == 1 ? "1 file" : "\(count) files")
    }

    static func showAllFiles(_ remaining: Int) -> String {
        localized(zh: "显示剩余 \(remaining) 个文件…", en: "Show \(remaining) more…")
    }

    static var collapseFiles: String { localized(zh: "收起", en: "Collapse") }

    static func unavailableTrayFiles(_ count: Int) -> String {
        localized(zh: "\(count) 个文件暂不可用，记录已保留", en: "\(count) files unavailable; records kept")
    }

    static var trayReadFailed: String { localized(zh: "文件架读取失败，原数据已保留", en: "Unable to load tray; original data kept") }
    static var traySaveFailed: String { localized(zh: "保存失败，本次更改未生效", en: "Unable to save; change was not applied") }
    static var trayBookmarkFailed: String { localized(zh: "无法访问此文件，请检查权限后重试", en: "Unable to access file; check permissions and retry") }
    static var trayFileUnavailable: String { localized(zh: "文件暂不可用，请连接磁盘后重试", en: "File unavailable; reconnect its drive and retry") }
    static var reloadTray: String { localized(zh: "重新加载文件架", en: "Reload tray") }

    static var openFile: String { localized(zh: "打开", en: "Open") }

    static var revealInFinder: String { localized(zh: "在 Finder 中显示", en: "Reveal in Finder") }

    static var copyToClipboard: String { localized(zh: "复制到剪贴板", en: "Copy to Clipboard") }

    static var removeFile: String { localized(zh: "移除", en: "Remove") }
}
