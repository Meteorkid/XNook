import Foundation
import SwiftUI
import Observation

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, permissions, display, integration, license, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: L10n.general
        case .permissions: L10n.localized(zh: "权限", en: "Permissions")
        case .display: L10n.display
        case .integration: L10n.integration
        case .license: L10n.license
        case .about: L10n.about
        }
    }
    var icon: String {
        switch self {
        case .general: "gearshape.fill"
        case .permissions: "hand.raised.fill"
        case .display: "paintbrush.fill"
        case .integration: "rectangle.connected.to.line.below"
        case .license: "checkmark.seal.fill"
        case .about: "info.circle.fill"
        }
    }
}

struct SettingsSearchEntry: Identifiable, Equatable {
    let id: String
    let pane: SettingsPane
    let title: String
    let keywords: String

    static var all: [Self] { [
        .init(id: "softwareLicense", pane: .license, title: L10n.license, keywords: "授权 邀请码 激活 购买 试用 续费 设备 license activation trial purchase renew device"),
        .init(id: "globalPanelShortcut", pane: .general, title: L10n.globalPanelShortcut, keywords: "全局快捷唤出 快捷键 键盘 组合 唤出 global shortcut hotkey keyboard summon reveal panel"),
        .init(id: "applicationAppearance", pane: .display, title: L10n.applicationAppearance, keywords: "应用外观 系统 深色 浅色 appearance system dark light theme"),
        .init(id: "islandBackgroundStyle", pane: .display, title: L10n.islandBackgroundStyle, keywords: "岛背景 跟随外观 黑色 浅色 玻璃 island background black light glass preset"),
        .init(id: "islandGlassDepth", pane: .display, title: L10n.islandGlassDepth, keywords: "玻璃深浅 玻璃 深浅 透明度 glass depth tint transparency"),
        .init(id: "mediaAmbientStyle", pane: .display, title: L10n.localized(zh: "媒体氛围", en: "Media Ambience"), keywords: "音乐 封面柔光 高亮 动态模糊 背景 media music artwork glow ambient moving blur background"),
        .init(id: "panelLayoutLibrary", pane: .display, title: L10n.localized(zh: "布局方案", en: "Layouts"), keywords: "默认布局 内置布局 预设 自定义布局 保存 重命名 方案 布局集市 方案库 社区 分享 导出 导入 撤销布局 templates presets custom layouts save rename profiles gallery library community export import share undo JSON"),
        .init(id: "panelPlugins", pane: .display, title: L10n.pluginMarket, keywords: "插件集市 官方 社区 订阅 管理插件 系统状态 CPU 处理器 内存 电池 电量 网速 网络 流量 双城时钟 世界时钟 城市 时区 时差 项目倒计时 截止时间 常驻小岛 插件作品 导入 创作 分享 导出 更新 回退 本地 official community system memory ram battery network speed plugin plugins market world clock dual city time zone timezone project countdown deadline pin overview import create export update rollback"),
        .init(id: "panelLayoutEditor", pane: .display, title: L10n.settingsLayoutEditor, keywords: "网格 布局 编辑 组件 组合 grid layout editor widget modules"),
        .init(id: "panelAutoSize", pane: .display, title: L10n.panelAutoSize, keywords: "面板 自动 尺寸 宽度 收窄 panel automatic auto size width narrow"),
        .init(id: "panelHeightMode", pane: .display, title: L10n.panelHeightMode, keywords: "面板 高度 自动 手动 自定义 上限 最大 最大高度 贴合 内容 留白 panel height automatic manual custom limit maximum max fit content blank space"),
        .init(id: "panelBaseHeight", pane: .display, title: L10n.panelBaseHeight, keywords: "面板 最大高度 高度 尺寸 panel max maximum height size"),
        .init(id: "panelWidth", pane: .display, title: L10n.panelWidth, keywords: "面板 宽度 尺寸 panel width size"),
        .init(id: "lyricsOffset", pane: .display, title: L10n.lyricsOffset, keywords: "歌词延迟 歌词偏移 歌词校正 提前 延后 慢半拍 lyrics lyric offset delay timing sync"),
        .init(id: "showLyrics", pane: .display, title: L10n.showLyrics, keywords: "显示歌词 歌词不显示 lyrics lyric show missing enable"),
        .init(id: "captionSpeechEngine", pane: .display, title: L10n.captionSpeechEngine, keywords: "语音引擎 识别引擎 多语言 并行 双语 SpeechAnalyzer 模型 speech engine analyzer multilingual bilingual model"),
        .init(id: "captionLanguage", pane: .display, title: L10n.captionRecognitionLanguage, keywords: "识别语言 语种 中文 英文 自动 语音识别 字幕 language locale speech recognition chinese english auto caption"),
        .init(id: "captionSource", pane: .display, title: L10n.captionSourcePreference, keywords: "字幕来源 来源 优先 音乐 歌词 视频 画面 冲突 同时播放 source priority lyrics video ocr conflict"),
        .init(id: "pretranscript", pane: .display, title: L10n.pretranscriptTitle, keywords: "预转写 提前 领先 零延迟 本地视频 QuickTime 音字同步 lookahead pretranscribe ahead lead latency sync local video quicktime"),
        .init(id: "mediaSource", pane: .display, title: L10n.mediaSource, keywords: "媒体来源 切换媒体 播放器 音源 锁定 跟随 now playing apple music spotify qq音乐 网易云 哔哩哔哩 b站 media source player switch lock"),
        .init(id: "expandedInactivity", pane: .general, title: L10n.expandedInactivityHide, keywords: "自动隐藏 自动收起 无操作 超时 auto hide inactivity timeout collapse"),
        .init(id: "hoverExit", pane: .general, title: L10n.hoverExitCollapseDelay, keywords: "自动隐藏 鼠标移出 收起延迟 hover exit delay collapse"),
        .init(id: "hideInFullscreen", pane: .general, title: L10n.hideInFullscreen, keywords: "全屏隐藏 自动隐藏 fullscreen full screen hide"),
        .init(id: "permission-screenRecording", pane: .permissions, title: L10n.localized(zh: "屏幕与系统音频录制", en: "Screen & System Audio Recording"), keywords: "屏幕录制 系统音频 字幕不显示 录屏 授权 隐私 screen recording system audio capture caption permission privacy"),
        .init(id: "permission-speechRecognition", pane: .permissions, title: L10n.localized(zh: "语音识别", en: "Speech Recognition"), keywords: "语音识别 字幕 授权 隐私 speech recognition caption permission privacy"),
        .init(id: "permission-calendar", pane: .permissions, title: L10n.openCalendarsButton, keywords: "日历权限 日历不显示 授权 隐私 calendar permission access authorization privacy"),
        .init(id: "permission-automationMusic", pane: .permissions, title: L10n.localized(zh: "自动化 · Apple Music", en: "Automation · Apple Music"), keywords: "自动化权限 音乐控制 Apple Music 播放 automation permission media playback"),
        .init(id: "permission-automationSpotify", pane: .permissions, title: L10n.localized(zh: "自动化 · Spotify", en: "Automation · Spotify"), keywords: "自动化权限 音乐控制 Spotify 播放 automation permission media playback"),
        .init(id: "permission-loginItems", pane: .permissions, title: L10n.openLoginItemsButton, keywords: "登录项权限 开机启动批准 login items approval permission startup"),
        .init(id: "launchAtLogin", pane: .general, title: L10n.launchAtLogin, keywords: "开机启动 登录启动 launch login startup"),
        .init(id: "language", pane: .general, title: L10n.language, keywords: "语言 中文 英文 language chinese english"),
        .init(id: "showOnAllSpaces", pane: .general, title: L10n.showOnAllSpaces, keywords: "所有桌面空间 多桌面 all spaces desktops"),
        .init(id: "hoverToExpand", pane: .general, title: L10n.hoverToExpand, keywords: "悬停展开 hover expand"),
        .init(id: "scrollDownToExpand", pane: .general, title: L10n.scrollDownToExpand, keywords: "下滑展开 scroll expand"),
        .init(id: "activityNotificationsEnabled", pane: .general, title: L10n.activityEnabled, keywords: "提示 通知 到时提醒 完成任务 activity notification deadline reminder"),
        .init(id: "quietHoursEnabled", pane: .general, title: L10n.enableQuietHours, keywords: "静默 静音 勿扰 时段 quiet hours silent mute"),
        .init(id: "calendarReminderActivityEnabled", pane: .general, title: L10n.activityCalendarEnabled, keywords: "日历文字 提醒 calendar visual reminder"),
        .init(id: "calendarReminderSoundEnabled", pane: .general, title: L10n.enableCalendarReminderSound, keywords: "日历声音 提醒 calendar sound reminder"),
        .init(id: "islandHeight", pane: .display, title: L10n.islandHeight, keywords: "岛高度 尺寸 island height size"),
        .init(id: "islandWidth", pane: .display, title: L10n.islandWidth, keywords: "岛宽度 尺寸 island width size"),
        .init(id: "islandHeightWithLyrics", pane: .display, title: L10n.islandHeightWithLyrics, keywords: "歌词岛高度 尺寸 island lyrics height size"),
        .init(id: "islandWidthWithLyrics", pane: .display, title: L10n.islandWidthWithLyrics, keywords: "歌词岛宽度 尺寸 island lyrics width size"),
        .init(id: "showTickerLine", pane: .display, title: L10n.showTickerLine, keywords: "曲目信息 滚动 ticker track info"),
        .init(id: "tickerSpeed", pane: .display, title: L10n.tickerSpeed, keywords: "滚动速度 ticker scroll speed"),
        .init(id: "reduceMotion", pane: .display, title: L10n.reduceMotion, keywords: "减少动态 减弱动画 无障碍 reduce motion accessibility animation"),
        .init(id: "showNookFlowHistory", pane: .display, title: L10n.showNookFlowHistory, keywords: "任务历史 最近任务 nookflow recent task history"),
        .init(id: "showTaskInboxShortcut", pane: .display, title: L10n.showTaskInboxShortcut, keywords: "待办 待办入口 待办0 收件箱 概览待办 隐藏 开关 task inbox shortcut overview hide show"),
        .init(id: "nookFlowHistoryDisplayLimit", pane: .display, title: L10n.nookFlowHistoryDisplayLimit, keywords: "任务历史 数量 nookflow history limit count"),
        .init(id: "autoCheckForUpdates", pane: .about, title: L10n.autoCheckForUpdates, keywords: "自动检查更新 automatic check update"),
        .init(id: "autoDownloadUpdates", pane: .about, title: L10n.autoDownloadUpdates, keywords: "自动下载更新 automatic download update background"),
        .init(id: "autoInstallUpdates", pane: .about, title: L10n.autoInstallUpdates, keywords: "自动安装更新 空闲安装 automatic install idle restart update"),
        .init(id: "checkForUpdates", pane: .about, title: L10n.checkForUpdates, keywords: "检查更新 下载 安装 新版本 备份 回退 GitHub check update download install backup release"),
        .init(id: "claudeCompletionEnabled", pane: .integration, title: L10n.claudeCompletion, keywords: "Claude Code AI 人工智能 完成提示 stop hook completion notification")
    ] }

    static func matches(_ query: String) -> [Self] {
        let text = normalized(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 200 else { return [] }
        let terms = text.split(whereSeparator: \.isWhitespace)
        return all.enumerated().compactMap { index, entry -> (Int, Int, Self)? in
            let title = normalized(entry.title), id = normalized(entry.id)
            let searchable = title + " " + id + " " + normalized(entry.keywords)
            guard terms.allSatisfy({ searchable.contains($0) }) else { return nil }
            let score = (title == text || id == text) ? 0 : (title.contains(text) ? 1 : 2)
            return (score, index, entry)
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

@Observable @MainActor
final class SettingsSearchState {
    var query = "" {
        didSet { if isSearching { targetID = nil } }
    }
    private(set) var pane: SettingsPane = .general
    private(set) var targetID: String?
    var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var results: [SettingsSearchEntry] { SettingsSearchEntry.matches(query) }

    func navigate(to entry: SettingsSearchEntry) {
        guard SettingsSearchEntry.all.contains(where: { $0.id == entry.id && $0.pane == entry.pane }) else { return }
        pane = entry.pane
        query = ""
        targetID = entry.id
    }

    func selectPane(_ selection: SettingsPane) {
        pane = selection
        query = ""
        targetID = nil
    }
}


extension View {
    /// 搜索结果与真实设置行共用同一个稳定锚点；定位不会修改设置值。
    func settingsSearchTarget(id: String, highlightedID: String?) -> some View {
        background {
            if highlightedID == id {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.12))
                    .expandedPanelDebugFrame(id: "setting-highlight-" + id)
            }
        }
        .id(id)
        .accessibilityIdentifier("setting-" + id)
        .expandedPanelDebugFrame(id: "setting-" + id)
    }
}
