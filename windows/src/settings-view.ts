import type { Settings } from './domain';
import type { GifInfo, IslandPreferences, UpdateStatus, CaptionDevice, LicenseStatus } from './bridge';
import { t } from './i18n';
import { layoutPresets } from './layout';
import { widgetIds, type SavedLayout, type WidgetId } from './preferences';
const escape = (value: unknown): string => String(value).replace(/[&<>"']/g, c => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' })[c]!);
const dateTime = (value: string): string => { const date = new Date(value); return Number.isNaN(date.valueOf()) ? '—' : date.toLocaleString(); };
export function settingsView(settings: Settings, shared: IslandPreferences, gifs: GifInfo[], update: UpdateStatus | null, blocked: boolean, sharedReady: boolean, backupPath: string | null = null, captionDevices: CaptionDevice[] = [], license: LicenseStatus | null = null): string {
  const disabled = blocked ? ' disabled' : '';
  const licenseLabel = license ? ({
    trial: t('试用中','Trial'), licensed: t('已授权','Licensed'), needsConnection: t('需要联网','Connection required'),
    expired: t('授权已到期','License expired'), invalid: t('授权不可用','License unavailable'),
    unconfigured: t('开发版','Development build'), error: t('授权状态不可读','License state unavailable'),
  } as Record<string, string>)[license.state] || license.state : t('读取中','Loading');
  const kindLabel = license && license.kind !== 'trial'
    ? ({ lifetime: t('永久','Lifetime'), annual: t('一年','1 year'), monthly: t('一个月','1 month'), trial: t('试用','Trial') } as Record<string, string>)[license.kind] || ''
    : '';
  const licenseCard = license ? `<div class="license-card" data-license-state="${license.state}"><div class="license-status"><span class="license-badge">${licenseLabel}${kindLabel ? ` · ${kindLabel}` : ''}</span><small>${escape(license.message)}</small></div><div class="license-meta"><span>${t('设备','Device')} <code>${escape(license.deviceId || '—')}</code></span>${license.deadline ? `<span>${t('离线期限','Offline until')} ${dateTime(license.deadline)}</span>` : ''}${license.entitlementEndsAt && license.state === 'licensed' ? `<span>${t('使用权至','Entitlement')} ${dateTime(license.entitlementEndsAt)}</span>` : ''}${license.enforcement ? `<span class="license-enforce">${t('服务端授权已启用','Server licensing enabled')}</span>` : ''}</div>${license.state === 'unconfigured' ? `<p class="hint">${t('开发包未注入 SOFTWARE_LICENSE_PUBLIC_KEY；正式构建才会向 imagentx.top 验证授权。','This development build has no SOFTWARE_LICENSE_PUBLIC_KEY; release builds verify licenses with imagentx.top.')}</p>` : `<div class="license-activate"><input id="license-code" maxlength="512" autocomplete="off" spellcheck="false" placeholder="${t('输入激活码','Enter activation code')}" aria-label="${t('激活码','Activation code')}"${disabled}><button class="subtle" data-action="license-activate"${disabled}>${license.state === 'licensed' ? t('更换','Replace') : t('激活','Activate')}</button>${license.state === 'needsConnection' ? `<button class="text-button" data-action="license-connect"${disabled}>${t('联网重试','Retry online')}</button>` : ''}${license.canDeactivate ? `<button class="text-button" data-action="license-deactivate"${disabled}>${t('解绑本机','Deactivate this PC')}</button>` : ''}</div>`}</div>` : `<p class="hint">${t('正在读取本机授权状态…','Reading license state…')}</p>`;
  const row = (label: string, english: string, control: string, help = '') => `<label class="setting"><span><b>${t(label, english)}</b>${help ? `<small>${help}</small>` : ''}</span>${control}</label>`;
  const check = (key: keyof Settings, label: string, english: string, help = '') => row(label, english, `<input id="setting-${key}" data-pref="${key}" type="checkbox" ${settings[key] ? 'checked' : ''}${disabled}>`, help);
  const number = (key: keyof Settings, label: string, english: string, min: number, max: number, step = 1) => row(label, english, `<input class="setting-number" data-pref="${key}" type="number" min="${min}" max="${max}" step="${step}" value="${settings[key]}"${disabled}>`);
  const select = (key: keyof Settings, label: string, english: string, options: [string,string,string][]) => row(label, english, `<select data-pref="${key}"${disabled}>${options.map(([value,zh,en]) => `<option value="${value}" ${settings[key] === value ? 'selected' : ''}>${t(zh,en)}</option>`).join('')}</select>`);
  const selectedDevice = settings.captionDevice || '';
  const selectedDeviceKnown = captionDevices.some(device => device.name === selectedDevice);
  const captionDeviceOptions = [`<option value="" ${selectedDevice ? '' : 'selected'}>${t('默认输出设备','Default output device')}</option>`]
    .concat(captionDevices.map(device => `<option value="${escape(device.name)}" ${device.name === selectedDevice ? 'selected' : ''}>${escape(device.name)}${device.isDefault ? ` · ${t('默认','default')}` : ''}</option>`))
    .concat(selectedDevice && !selectedDeviceKnown ? [`<option value="${escape(selectedDevice)}" selected>${escape(selectedDevice)} · ${t('当前不可用','unavailable')}</option>`] : [])
    .join('');
  const section = (label: string, english: string, content: string) => `<details class="preference-section" open><summary>${t(label,english)}</summary><div class="settings-group">${content}</div></details>`;
  const button = (action: string, zh: string, en: string, attrs = '') => `<button class="subtle" data-action="${action}" ${attrs}>${t(zh,en)}</button>`;
  const widgetName = (id: WidgetId): string => ({
    media: t('音乐','Music'), calendar: t('日历','Calendar'), notes: t('笔记','Notes'), files: t('文件架','Files'),
  })[id];
  const layoutEditor = (enabled: WidgetId[], saved: SavedLayout[]): string => {
    const order = [...enabled, ...widgetIds.filter(id => !enabled.includes(id))];
    const rows = order.map(id => {
      const visible = enabled.includes(id), index = enabled.indexOf(id);
      return `<div class="layout-row${visible ? '' : ' is-hidden'}" data-widget-row="${id}">
        <span class="layout-grip" aria-hidden="true"${visible ? '' : ' data-disabled="true"'}>⠿</span>
        <span class="layout-index">${visible ? index + 1 : '—'}</span>
        <span class="layout-name"><b>${widgetName(id)}</b><small>${visible ? t('概览中显示','Visible in overview') : t('已隐藏','Hidden')}</small></span>
        <span class="layout-actions">
          <button data-action="layout-move" data-id="${id}" data-delta="-1" class="layout-arrow" ${visible && index > 0 ? '' : 'disabled'} aria-label="${t('上移','Move up')}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="m6 14 6-6 6 6"/></svg></button>
          <button data-action="layout-move" data-id="${id}" data-delta="1" class="layout-arrow" ${visible && index >= 0 && index < enabled.length - 1 ? '' : 'disabled'} aria-label="${t('下移','Move down')}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="m6 10 6 6 6-6"/></svg></button>
          <button data-action="layout-toggle" data-id="${id}" class="layout-toggle${visible ? ' on' : ''}" aria-pressed="${visible}">${visible ? t('隐藏','Hide') : t('显示','Show')}</button>
        </span>
      </div>`;
    }).join('');
    const presets = layoutPresets.map(p => `<button class="layout-preset${enabled.join('|') === p.widgets.join('|') ? ' is-active' : ''}" data-action="layout-preset" data-id="${p.id}" aria-pressed="${enabled.join('|') === p.widgets.join('|')}">${t(p.label, p.labelEn)}</button>`).join('');
    const savedChips = saved.map(layout => `<span class="saved-layout${enabled.join('|') === layout.widgets.join('|') ? ' is-active' : ''}"><button data-action="layout-apply-saved" data-id="${escape(layout.id)}" title="${escape(layout.name)}">${escape(layout.name)}</button><button data-action="layout-delete-saved" data-id="${escape(layout.id)}" aria-label="${t('删除方案','Delete layout')}">×</button></span>`).join('');
    return `<div class="layout-editor" data-layout-editor><div class="layout-list">${rows}</div><div class="layout-presets"><span>${t('布局方案','Layout presets')}</span>${presets}<button class="text-button" data-action="layout-reset">${t('恢复默认','Reset')}</button></div><div class="layout-library"><span>${t('我的方案','My layouts')}</span>${savedChips || `<span class="layout-empty">${t('尚未保存','None saved')}</span>`}<button class="text-button" data-action="layout-save">${t('保存当前布局…','Save current layout…')}</button></div><div class="layout-save-row" data-layout-save-row hidden><input id="layout-name" maxlength="24" placeholder="${t('方案名称','Layout name')}" aria-label="${t('方案名称','Layout name')}"><button class="subtle" data-action="layout-save-confirm">${t('保存','Save')}</button><button class="text-button" data-action="layout-save-cancel">${t('取消','Cancel')}</button></div><div class="layout-canvas-link"><span><b>${t('12 列画布','12-column canvas')}</b><small>${t('画布页支持自由拖动、缩放和最多 50 套方案；此处的顺序只影响概览卡片。','The Canvas page supports free drag, resize and up to 50 layouts; this order only affects overview cards.')}</small></span><button class="subtle" data-action="view:canvas">${t('打开画布','Open canvas')}</button></div><p class="hint">${t('拖动左侧手柄调整顺序，顺序同时决定概览卡片排列。','Drag the grip to reorder; this order also drives the overview grid.')}</p></div>`;
  };
  return `<div class="widget-header"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9 3-1 3-3 1 1 3-2 2 2 2-1 3 3 1 1 3h6l1-3 3-1-1-3 2-2-2-2 1-3-3-1-1-3z"/><circle cx="12" cy="12" r="3"/></svg><b>${t('设置')}</b><span class="grow"></span></div>`
    + `<label class="settings-search"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.6-3.6"/></svg><input id="settings-search" type="search" autocomplete="off" placeholder="${t('搜索设置','Search settings')}" aria-label="${t('搜索设置','Search settings')}"></label>`
    + `<p class="settings-empty" data-settings-empty hidden>${t('没有匹配的设置','No matching settings')}</p>`
    + section('外观与语言','Appearance and language', select('appearance','外观','Appearance',[['dark','深色','Dark'],['light','浅色','Light'],['system','跟随系统','System']])
      + select('backgroundStyle','面板背景','Panel background',[['solid','跟随外观','Follow appearance'],['black','纯黑','Black'],['light','浅色','Light'],['glass','玻璃（Acrylic）','Glass (Acrylic)']])
      + select('mediaAmbientStyle','媒体氛围','Media ambience',[['off','关闭','Off'],['glow','封面柔光','Artwork glow'],['dynamicBlur','动态模糊','Moving blur']])
      + select('language','语言','Language',[['auto','跟随系统','System'],['zh','中文','中文'],['en','English','English']])
      + check('reduceMotion','减少动态效果','Reduce motion') + select('jellyIntensity','果冻强度','Jelly intensity',[['off','关闭','Off'],['low','低','Low'],['medium','中','Medium'],['high','高','High']])
      + check('magnetic','鼠标靠近时轻微吸附','Magnetic hover') + check('hideCursor','悬停时隐藏光标','Hide cursor while hovering'))
    + section('窗口尺寸','Window dimensions', number('islandWidth','药丸宽度','Island width',40,600) + number('islandHeight','药丸高度','Island height',8,120)
      + number('lyricsIslandWidth','歌词药丸宽度','Ticker island width',60,800) + number('lyricsIslandHeight','歌词药丸高度','Ticker island height',10,160)
      + number('panelWidth','面板宽度','Panel width',160,1200) + number('panelHeight','面板最大高度','Maximum panel height',160,1000))
    + section('授权与试用','License and trial', licenseCard)
    + section('面板布局','Panel layout', check('canvasPrimary','画布作为主面板','Use canvas as the main panel',t('默认开启；关闭后回到“概览卡片”旧首页。画布仍是独立工具页。','On by default; turning it off restores the classic overview home. The canvas remains available as its own page.')) + layoutEditor(settings.enabledWidgets as WidgetId[], settings.savedLayouts || []))
    + section('全局快捷键','Global shortcut', `<div class="shortcut-row"><span class="shortcut-value${settings.globalShortcut ? '' : ' is-empty'}" id="shortcut-value">${settings.globalShortcut ? escape(settings.globalShortcut) : t('未设置','Not set')}</span><button class="subtle" data-action="shortcut-record">${t('录制','Record')}</button><button class="text-button" data-action="shortcut-clear" ${settings.globalShortcut ? '' : 'disabled'}>${t('清除','Clear')}</button></div><p class="hint">${t('任意应用中展开/收起面板；组合键必须包含 Ctrl、Alt 或 Win。','Toggle the panel from any app; the combination must include Ctrl, Alt or Win.')}</p>`)
    + section('面板与交互','Panel and interaction', check('showHistory','显示任务历史','Show focus history') + number('historyLimit','历史显示条数','History entries',1,20)
      + check('activityNotificationsEnabled','显示短提示','Show brief activity notices',t('Claude Code 完成、日历提醒与任务截止会在收起胶囊中短暂显示','Claude Code completions, calendar reminders and task deadlines appear briefly in the collapsed island'))
      + check('hoverExpand','悬停展开','Expand on hover') + check('scrollExpand','上下滑动展开与收起','Swipe down to expand, up to collapse')
      + number('hoverExitDelayMs','悬停移出收起延迟（毫秒）','Hover exit delay (ms)',0,10000)
      + number('idleCollapseMs','空闲收起延迟（毫秒，0 关闭）','Idle collapse delay (ms, 0 disables)',0,600000))
    + section('歌词与 GIF','Lyrics and GIF', check('lyricsEnabled','同步歌词','Synchronized lyrics',t('联网查询 LRCLIB，发送曲名、歌手、专辑和时长'))
      + check('showTicker','显示收起曲目信息','Show collapsed track information') + number('tickerSpeed','跑马灯速度（像素/秒）','Ticker speed (px/s)',1,200)
      + row('当前 GIF','Selected GIF', `<select data-pref="selectedGifId"${disabled}><option value="">${t('默认波形','Default waveform')}</option>${gifs.map(gif => `<option value="${escape(gif.id)}" ${settings.selectedGifId === gif.id ? 'selected' : ''}>${escape(gif.name)}</option>`).join('')}</select>`)
      + `<div class="settings-actions">${button('gif-import','导入 GIF','Import GIF',disabled)}${button('gif-delete','删除所选 GIF','Delete selected GIF', !settings.selectedGifId || blocked ? 'disabled' : '')}</div>`)
    + section('实时字幕','Live captions', check('showLiveCaptions','启用实时字幕','Enable live captions',t('捕获系统正在播放的声音，在收起胶囊中显示本机识别结果；不保存录音、不上传。','Captures the sound your system is playing and shows on-device recognition in the collapsed island; no recording is kept and nothing is uploaded.'))
      + select('captionLanguage','识别语言','Recognition language',[['auto','跟随系统','System'],['zh-CN','中文','Chinese'],['en-US','English','English']])
      + row('输出设备','Output device',`<select id="caption-device" data-pref="captionDevice"${disabled}>${captionDeviceOptions}</select>`)
      + `<div class="caption-state"><span>${t('字幕状态','Caption status')}</span><b id="caption-status" data-state="idle">${t('未启用','Disabled')}</b></div>`
      + `<div class="settings-actions">${button('caption-restart','重启字幕','Restart captions')}</div>`
      + `<p class="hint" id="caption-help">${t('使用 Windows 本机离线听写（Windows SAPI）。系统音频只在本机内存中切段，识别用的临时 WAV 在系统临时目录内即用即删，不上传、不长期保留；识别质量取决于已安装的中文/英文语音包。','Uses Windows on-device dictation (Windows SAPI). System audio is segmented in memory; temporary WAV files live in the system temp folder and are deleted right after recognition. Nothing is uploaded or retained. Accuracy depends on the installed Chinese/English speech pack.')}</p>`)
    + section('日历与提醒','Calendar and reminders', check('autoRefreshCalendars','自动刷新本地日历','Refresh local calendars automatically')
      + check('calendarReminderActivityEnabled','日历提醒显示短提示','Show calendar activity notices',t('在收起胶囊中短暂显示将要开始的日程；声音仍由下方开关单独控制','Show upcoming events briefly in the collapsed island; sound stays independently controlled below'))
      + check('reminderEnabled','播放日历提醒音','Play calendar reminders') + number('reminderLeadMinutes','提前提醒分钟数','Reminder lead (minutes)',0,1440)
      + select('reminderSound','提醒声音','Reminder sound',[['default','默认','Default'],['asterisk','提示','Asterisk'],['exclamation','注意','Exclamation']])
      + `<div class="settings-actions">${button('reminder-test','试听提醒音','Preview reminder sound')}</div>`
      + check('quietHoursEnabled','启用勿扰时段','Enable quiet hours')
      + row('勿扰开始','Quiet hours start',`<input data-pref="quietHoursStart" type="time" value="${settings.quietHoursStart}"${disabled}>`)
      + row('勿扰结束','Quiet hours end',`<input data-pref="quietHoursEnd" type="time" value="${settings.quietHoursEnd}"${disabled}>`))
    + section('系统与更新','System and updates', check('followPointer','跟随鼠标所在显示器','Follow pointer display') + check('hideInFullscreen','全屏应用时隐藏','Hide for fullscreen apps')
      + check('visibleOnAllDesktops','所有虚拟桌面可见','Visible on all virtual desktops') + check('launchAtLogin','登录时启动','Launch at login')
      + check('autoCheckUpdates','自动检查更新','Check for updates automatically')
      + `<div class="update-summary">${update ? escape(update.message) : t('尚未检查更新','Updates have not been checked')}</div><div class="settings-actions">${button('updates-check','检查更新','Check updates')}${button('updates-open','打开发布页','Open release page', update?.url ? '' : 'disabled')}${button('updates-install','下载并运行安装包','Download and run installer', update?.downloadUrl ? '' : 'disabled')}</div>`)
    + section('Claude Code','Claude Code', check('claudeCompletionEnabled','接收 Claude Code 完成通知','Receive Claude Code completion notices',t('本机回环接收，只处理 Stop 事件，不读取会话正文；在 Claude Code 中合并下方 Hook 后生效','Local loopback receiver handles only Stop events and never reads conversation content; merge the hook below into Claude Code to activate'))
      + `<div class="claude-state"><span>${t('接收状态','Receiver status')}</span><b id="claude-status" data-state="disabled">${t('未启用','Disabled')}</b></div>`
      + `<div class="settings-actions">${button('claude-copy-config','复制 Hook 配置','Copy hook config','id="claude-copy-config" disabled')}</div>`
      + `<p class="hint" id="claude-help">${t('开启后复制配置，合并到 ~/.claude/settings.json 的 hooks.Stop 数组。只用 127.0.0.1 回环与一次性令牌接收，退出或关闭开关即停止监听。','Enable, copy the config, and merge it into hooks.Stop in ~/.claude/settings.json. The receiver uses a 127.0.0.1 loopback endpoint with a per-session token and stops when disabled or the app exits.')}</p>`)
    + section('双岛联动','Island switching', row('启用横滑切换','Enable horizontal switching',`<input data-shared="swipeEnabled" type="checkbox" ${shared.swipeEnabled ? 'checked' : ''} ${sharedReady ? '' : 'disabled'}>`)
      + row('切换灵敏度','Swipe sensitivity',`<select data-shared="sensitivity" ${sharedReady ? '' : 'disabled'}>${[['low','低','Low'],['medium','中','Medium'],['high','高','High']].map(([v,z,e])=>`<option value="${v}" ${shared.sensitivity===v?'selected':''}>${t(z,e)}</option>`).join('')}</select>`)
      + row('启动显示','Show on startup',`<select data-shared="startupDisplay" ${sharedReady ? '' : 'disabled'}>${[['lastUsed','上次使用','Last used'],['xnook','XNook','XNook'],['xisland','XIsland','XIsland']].map(([v,z,e])=>`<option value="${v}" ${shared.startupDisplay===v?'selected':''}>${t(z,e)}</option>`).join('')}</select>`)
      + `<p class="hint" id="peer-detail"></p><div class="settings-actions">${button('switch','切换到 XIsland','Switch to XIsland','disabled')}</div>`)
    + section('隐私与数据','Privacy and data', `<p class="hint">${t('不收集遥测。笔记、任务、文件引用、日历缓存与设置只保存在本机。歌词查询会把曲名、歌手、专辑和时长发送到 LRCLIB；更新检查只访问发布页，两者都可在上方的歌词与系统分区关闭。诊断信息仅在你点击复制时生成，不包含笔记正文或文件内容。','No telemetry. Notes, tasks, file references, calendar caches and settings stay on this device. Lyrics lookup sends title, artist, album and duration to LRCLIB; update checks only contact the release page; both can be disabled above. Diagnostics are generated only when you copy them and never include note bodies or file contents.')}</p>`)
    + section('数据与恢复','Data and recovery',`<p class="hint">${t('读取失败时会保护原件。恢复操作先备份，再创建空数据。','Read failures protect the original file. A reset backs it up before creating an empty store.')}</p><div class="settings-actions">${button('store-reload','重新读取','Read again')}${button('store-recover','备份并恢复为空数据','Back up and reset')}${backupPath ? button('store-backup','查看备份','Show backup',`title="${escape(backupPath)}"`) : ''}</div>`)
    + `<section class="about"><div class="about-head"><b>XNook</b><span>${escape(update?.currentVersion || '0.4.2')} · ${t('Windows 客户端','Windows client')}</span></div><p>${t('对齐 macOS 1.5.0 的音乐、日程、笔记、文件架与 NookFlow。源码可用，非商业许可。','A Windows client aligned with macOS 1.5.0: music, calendar, notes, files and NookFlow. Source-available, non-commercial license.')}</p><div class="settings-actions"><button class="subtle" data-action="diagnostics-copy">${t('复制诊断信息','Copy diagnostics')}</button></div></section>`;
}
