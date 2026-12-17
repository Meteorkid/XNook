import './styles.css';
import { getCurrentWebviewWindow } from '@tauri-apps/api/webviewWindow';
import { listen } from '@tauri-apps/api/event';
import { bridge, native, type CalendarFile, type PeerStatus, type GifInfo, type IslandPreferences, type UpdateStatus, type ClaudeStatus, type CaptionStatus, type CaptionDevice, type LicenseStatus } from './bridge';
import { captionLineIsFresh, captionLineVisible, captionStatusLabel, resolveCaptionLocale } from './caption';
import { addFiles, deleteNote, emptyStore, endSession, historyPage, linkFiles, linkNote, newNote, noteTitle, openLinkedNote, refreshLinkedNote, resumeSession, searchNotes, startSession, undoDeleteNote, type Note, type FlowSession, type Settings, type CalendarSource } from './domain';
import { StoreController } from './storage';
import type { CalendarEvent } from './calendar';
import { CalendarClient } from './calendar-client';
import { LyricsController, currentLyric, emptyMedia, mediaPosition, trackKey, type Lyrics } from './lyrics';
import { panelShortcut } from './keyboard';
import { extractAmbientPalette, paletteCss, type AmbientPalette } from './media-ambient';
import { ActivityCenter, type ActivityKind } from './activity';
import { ExitGate } from './exit';
import { MediaSelection, type MediaAction } from './media-selection';
import { CollapsePolicy, effectiveAppearance, jellyScale, magneticOffset, parsePreferences, protectsPanel, widgetIds, windowSize, type WidgetId } from './preferences';
import { deleteLayout, moveWidget, presetWidgets, saveLayout, toggleWidget } from './layout';
import { html, language, locale, setLanguage, t } from './i18n';
import { settingsView } from './settings-view';
import { canSwitchPeer, peerActionDetail } from './peer-state';
import { planReminders, RefreshScheduler } from './calendar-services';
import { calendarSourceColor, eventsForDay, eventStatus, overviewEvents, visibleDates } from './calendar-view';
import { fileStatusMap, formatFileSize, type FileStatus } from './file-status';
import { PillGesture } from './pill-gesture';
import {
  canvasAllowedColumns, canvasAllowedRows, canvasLayoutError, canvasMinimumRows, canvasModuleIds, canvasProfileNameError, canvasTemplateLayout,
  canvasTemplates, defaultCanvasLayout, deleteCanvasProfile, isValidCanvasLayout, moveCanvasModule, normalizeCanvasLayout,
  resizeCanvasModule, reorderCanvasModule, saveCanvasProfile, setCanvasModuleVisible, type CanvasLayout, type CanvasModuleId,
} from './canvas';

type View = 'overview' | 'canvas' | 'media' | 'calendar' | 'notes' | 'files' | 'flow' | 'settings';
const labels: Record<View, string> = { overview: '概览', canvas: '画布', media: '音乐', calendar: '日历', notes: '笔记', files: '文件架', flow: 'NookFlow', settings: '设置' };
const shapes: Record<string, string> = {
  overview: '<rect x="3" y="3" width="7" height="7" rx="2"/><rect x="14" y="3" width="7" height="7" rx="2"/><rect x="3" y="14" width="7" height="7" rx="2"/><rect x="14" y="14" width="7" height="7" rx="2"/>',
  canvas: '<rect x="3" y="4" width="8" height="7" rx="2"/><rect x="13" y="4" width="8" height="4" rx="2"/><rect x="3" y="13" width="5" height="7" rx="2"/><rect x="10" y="10" width="11" height="10" rx="2"/>',
  media: '<path d="M9 18V5l12-2v13M9 8l12-2"/><ellipse cx="6" cy="18" rx="3" ry="3"/><ellipse cx="18" cy="16" rx="3" ry="3"/>',
  calendar: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v4m10-4v4M3 11h18m-13 4h2m4 0h2m-8 3h2"/>',
  notes: '<path d="M15 3H6a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3h12a3 3 0 0 0 3-3V9zM15 3v6h6M7 13h10m-10 4h7"/>',
  files: '<path d="M3 7h6l2-3h7a3 3 0 0 1 3 3v11a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z"/>',
  flow: '<path d="M12 3v4m0 10v4M3 12h4m10 0h4"/><circle cx="12" cy="12" r="5"/>',
  settings: '<path d="m9 3-1 3-3 1 1 3-2 2 2 2-1 3 3 1 1 3h6l1-3 3-1-1-3 2-2-2-2 1-3-3-1-1-3z"/><circle cx="12" cy="12" r="3"/>',
  close: '<path d="m6 6 12 12M6 18 18 6"/>', plus: '<path d="M12 5v14M5 12h14"/>',
  link: '<path d="M9 8H6a4 4 0 0 0 0 8h3m6-8h3a4 4 0 0 1 0 8h-3M8 12h8"/>',
  play: '<path d="m8 5 11 7-11 7z"/>', pause: '<path d="M8 5v14M16 5v14"/>',
  next: '<path d="m5 5 10 7-10 7zM19 5v14"/>', previous: '<path d="m19 5-10 7 10 7zM5 5v14"/>',
  arrow: '<path d="m9 6 6 6-6 6"/>', check: '<path d="m5 12 4 4L19 6"/>',
};
const icon = (name: string): string => html`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${shapes[name] || shapes.files}</svg>`;
const escape = (value: unknown): string => String(value).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
const formatTime = (seconds: number | null): string => seconds === null ? '—:—' : `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`;
const dayKey = (date: Date): string => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
const dateTime = (iso: string): string => new Date(iso).toLocaleString(locale(), { month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit' });
const formatAgendaDate = (key: string): string => {
  const date = new Date(`${key}T12:00:00`);
  return date.toLocaleDateString(locale(), { month: 'long', day: 'numeric' });
};
const formatAgendaWeekday = (key: string): string => {
  const date = new Date(`${key}T12:00:00`);
  return date.toLocaleDateString(locale(), { weekday: 'long' });
};
const root = document.querySelector<HTMLDivElement>('#app')!;
let exitControls: { element: HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement | HTMLButtonElement; disabled: boolean }[] = [];
const exitGate = new ExitGate(busy => {
  root.inert = busy; root.setAttribute('aria-busy', String(busy));
  if (busy) {
    exitControls = [...root.querySelectorAll<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement | HTMLButtonElement>('input, textarea, select, button')]
      .map(element => ({ element, disabled: element.disabled }));
    for (const { element } of exitControls) element.disabled = true;
    toast(t('正在保存并退出…'));
  } else {
    for (const { element, disabled } of exitControls) element.disabled = disabled;
    exitControls = [];
  }
});
function ensureEditing(): void { if (exitGate.pending) throw new Error(t('正在保存并退出，请稍候')); }
let expanded = false, view: View = 'overview', selectedNote: string | null = null, search = '', selectedDay = dayKey(new Date());
let flowDraft = '';
let allHistory = false, historyPageIndex = 0, selectedHistory: string | null = null;
let month = new Date(new Date().getFullYear(), new Date().getMonth(), 1);
let lastToday = dayKey(new Date());
let events: CalendarEvent[] = [], calendarWarnings: string[] = [], calendarErrors: string[] = [];
let deleted: Note | null = null, toastTimer: ReturnType<typeof setTimeout>;
let peer: PeerStatus = { installed: false, running: false, compatible: false, detail: t('正在检查 XIsland…') }, switching = false;
let media = emptyMedia(), lyrics: Lyrics | null = null, lyricStatus = '', mediaKey = '';
const ambientPaletteCache = new Map<string, AmbientPalette>();
let ambientGeneration = 0;
const activities = new ActivityCenter();
let lastDeadlineCheck = 0;
let canvasEditing = false;
let canvasDraft: CanvasLayout | null = null;
let canvasSelected: CanvasModuleId = 'media';
let canvasLibraryOpen = false;
let canvasLibraryError = '';
let canvasRenamingId: string | null = null;
let canvasRenamingDraft = '';
let mediaContentDirty = false, mediaSelectorDirty = false, seeking = false;
let recordingShortcut = false;
let hotkeyListenerReady = false, hotkeyEventCount = 0, hotkeyListenerError = '';
let claudeStatus: ClaudeStatus | null = null;
const emptyCaptionStatus = (): CaptionStatus => ({ state: 'idle', locale: 'zh-CN', message: null, lastError: null, startedAt: null, line: null, lineAt: null });
let captionStatus: CaptionStatus = emptyCaptionStatus();
let captionBusy = false;
let captionDevices: CaptionDevice[] = [];
let captionDevicesLoading = false;
let saveTimer: ReturnType<typeof setTimeout> | undefined, composing = false, mounted = false;
let gifs: GifInfo[] = [], gifData = '', gifStill = '', gifGeneration = 0;
let sharedPreferences: IslandPreferences = { swipeEnabled: true, sensitivity: 'medium', startupDisplay: 'lastUsed' }, sharedReady = false;
let updateStatus: UpdateStatus | null = null;
let licenseStatus: LicenseStatus | null = null;
let licenseBlocked = false;
let licenseStatusError = '';
let licenseCheckTimer: ReturnType<typeof setInterval> | null = null;
let licenseRenewTimer: ReturnType<typeof setInterval> | null = null;
let licenseDeadlineTimer: ReturnType<typeof setTimeout> | null = null;

function licenseBlocks(status: LicenseStatus | null): boolean {
  return !!status?.enforcement && ['needsConnection', 'expired', 'invalid', 'error'].includes(status.state);
}

function applyLicenseStatus(status: LicenseStatus): void {
  const wasBlocked = licenseBlocked;
  const previous = licenseStatus?.state;
  licenseStatus = status;
  licenseBlocked = licenseBlocks(status);
  licenseStatusError = '';
  if (licenseBlocked && !wasBlocked && native) { void bridge.captionStop().catch(() => {}); }
  scheduleLicenseDeadline();
  if (wasBlocked !== licenseBlocked || previous !== status.state) render();
}

function scheduleLicenseDeadline(): void {
  if (licenseDeadlineTimer) { clearTimeout(licenseDeadlineTimer); licenseDeadlineTimer = null; }
  const deadline = licenseStatus?.deadline ? new Date(licenseStatus.deadline).valueOf() : NaN;
  if (!licenseStatus?.enforcement || Number.isNaN(deadline)) return;
  const delay = Math.max(0, Math.min(deadline - Date.now() + 500, 0x7fffffff));
  licenseDeadlineTimer = setTimeout(() => { void refreshLicenseState(); }, delay);
}

async function refreshLicenseState(): Promise<void> {
  if (!native) return;
  try { applyLicenseStatus(await bridge.licenseStatus()); }
  catch (error) { licenseStatusError = String(error); licenseBlocked = true; render(); }
}

function startLicenseMonitoring(): void {
  if (!native || licenseCheckTimer) return;
  licenseCheckTimer = setInterval(() => { void refreshLicenseState(); }, 30_000);
  licenseRenewTimer = setInterval(() => {
    if (!licenseStatus?.enforcement || licenseStatus.state === 'unconfigured') return;
    void bridge.licenseRefresh().then(applyLicenseStatus).catch(() => { void refreshLicenseState(); });
  }, 6 * 3600_000);
  window.addEventListener('focus', () => { if (licenseStatus?.state !== 'unconfigured') void refreshLicenseState(); });
}
let nextAutomaticUpdate = 0, automaticUpdateBusy = false;
let lastBackupPath: string | null = null;
let pointerInside = false, expandedByHover = false, hoverEnteredAt = 0, dropActive = false, fileDragging = false, nativeDialog = false;
let panelActionAt = Date.now(), calendarServiceBusy = false, calendarServiceRequested = false;
let preferenceQueue = Promise.resolve(), sharedPreferenceQueue = Promise.resolve(), sharedPending = 0, sharedRevision = 0;
let confirmationAction: (() => Promise<void>) | null = null;
let fileStatuses = new Map<string,FileStatus>(), fileStatusBusy = false, fileStatusError = '', fileStatusRevision = 0, fileStatusRefreshRequested = false;
let contextMenuOpen = false, expandedHeight = 590, resizeFrame = 0;
let discardOnExit = false;
const pillGesture = new PillGesture();
const collapsePolicy = new CollapsePolicy();
const darkMedia = matchMedia('(prefers-color-scheme: dark)'), reducedMedia = matchMedia('(prefers-reduced-motion: reduce)');
const calendarClient = new CalendarClient();
let calendarGeneration = 0, calendarImportGeneration = 0;
let calendarController: AbortController | null = null, calendarImportController: AbortController | null = null;
const refreshScheduler = new RefreshScheduler({ read: bridge.refreshCalendar, validate: async (sources, signal) => {
  const { from, to } = calendarRange();
  const result = await calendarClient.expand(sources, from, to, signal);
  if (result.errors.length) throw new Error(result.errors.join('\n'));
} });
const storage = new StoreController(bridge, () => updateSaveStatus());
const lyricController = new LyricsController(bridge.lyrics);
const mediaSelection = new MediaSelection({ snapshot: bridge.media, control: bridge.control });
const store = () => storage.store;
const editDisabled = (): string => storage.blocked ? ' disabled' : '';
const reduceMotion = (): boolean => store().settings.reduceMotion || reducedMedia.matches;
const captionVisible = (): boolean => captionLineVisible(store().settings.showLiveCaptions, captionStatus);
const tickerVisible = (): boolean => activityVisible() || captionVisible() || (media.available && media.playing && (store().settings.showTicker || store().settings.lyricsEnabled));
const activityVisible = (): boolean => !expanded && !!activities.current && store().settings.activityNotificationsEnabled;
const visibleWidgets = (): View[] => store().settings.canvasPrimary
  ? ['canvas', ...store().settings.enabledWidgets, 'flow']
  : ['overview', 'canvas', ...store().settings.enabledWidgets, 'flow'];
const viewTitle = (item: View): string => item === 'canvas' && store().settings.canvasPrimary
  ? t('主页','Home') : t(labels[item]);
function activeTicker(): string {
  if (activityVisible() && activities.current) return activities.current.title;
  if (store().settings.lyricsEnabled) {
    const position = mediaPosition(media);
    const line = position === null ? -1 : currentLyric(lyrics?.lines || [], position);
    if (line >= 0 && lyrics?.lines[line]?.text) return lyrics.lines[line].text;
    if (lyrics?.plain.trim()) return lyrics.plain.trim().split('\n').find(Boolean) || '';
  }
  if (captionVisible() && captionStatus.line) return captionStatus.line;
  return store().settings.showTicker ? [media.title, media.artist].filter(Boolean).join(' — ') : '';
}
function syncActivity(): void {
  const bar = document.querySelector<HTMLElement>('.pill-ticker');
  const show = !expanded && (activityVisible() || captionVisible() || (media.available && media.playing && (store().settings.showTicker || store().settings.lyricsEnabled)));
  if (bar) bar.hidden = !show;
  root.dataset.ticker = String(tickerVisible());
  applyVisualPreferences();
  updateClock();
  if (!expanded) void resizeWindow();
}
/** 活动提示由队列统一调度；展开时走 toast，收起时占用跑马灯行。 */
function publishActivity(title: string, kind: ActivityKind = 'information', ttlMs = 5000, source = 'xnook', id: string = crypto.randomUUID()): void {
  if (!store().settings.activityNotificationsEnabled || !title.trim()) return;
  const accepted = activities.push({ source, id, title, kind, ttlMs });
  if (!accepted) return;
  if (expanded) { toast(title); return; }
  syncActivity();
}
function activityTick(): boolean {
  const changed = activities.tick();
  if (changed) syncActivity();
  return changed;
}
async function resizeWindow(): Promise<void> {
  const dimensions = windowSize(store().settings, expanded, tickerVisible());
  if (expanded) dimensions.height = measureExpandedHeight();
  else if (contextMenuOpen) { dimensions.height += 100; dimensions.width=Math.max(220,dimensions.width); }
  expandedHeight = dimensions.height;
  applyVisualPreferences();
  await bridge.resize(expanded, dimensions.width, dimensions.height);
}
function measureExpandedHeight(): number {
  const content = document.querySelector<HTMLElement>('#content'), inner = document.querySelector<HTMLElement>('#content-inner');
  const panel = document.querySelector<HTMLElement>('.panel');
  if (!content || !inner || !panel) return store().settings.panelHeight;
  const style = getComputedStyle(content);
  const other = [...panel.children].filter(node=>node!==content).reduce((sum,node)=>sum+(node as HTMLElement).offsetHeight,0);
  return Math.min(store().settings.panelHeight,Math.max(200,Math.ceil(inner.getBoundingClientRect().height+Number.parseFloat(style.paddingTop)+Number.parseFloat(style.paddingBottom)+other+10)));
}
function schedulePanelSize(): void {
  if (!expanded || resizeFrame) return;
  resizeFrame = requestAnimationFrame(()=>{ resizeFrame=0; const height=measureExpandedHeight(); if (expanded && Math.abs(height-expandedHeight)>1) void perform(resizeWindow); });
}
const contentObserver = new ResizeObserver(schedulePanelSize);
function applyVisualPreferences(): void {
  const settings = store().settings;
  setLanguage(settings.language); document.documentElement.lang = locale();
  document.documentElement.dataset.appearance = effectiveAppearance(settings, darkMedia.matches);
  document.documentElement.dataset.background = settings.backgroundStyle;
  document.documentElement.dataset.ambient = settings.mediaAmbientStyle;
  document.documentElement.style.colorScheme = document.documentElement.dataset.appearance;
  root.dataset.reduceMotion = String(reduceMotion()); root.dataset.hideCursor = String(settings.hideCursor);
  root.dataset.ticker = String(tickerVisible());
  const dimensions = windowSize(settings, expanded, tickerVisible());
  root.dataset.squashed=String(!expanded && dimensions.height<28);
  root.style.setProperty('--island-width', `${dimensions.width}px`);
  root.style.setProperty('--island-height', `${dimensions.height}px`);
  root.style.setProperty('--panel-width', `${settings.panelWidth}px`); root.style.setProperty('--panel-height', `${Math.min(settings.panelHeight,expandedHeight)}px`);
  root.dataset.playing = String(media.available && media.playing);
  root.style.setProperty('--jelly-scale', String(jellyScale(settings.jellyIntensity)));
  if (reduceMotion() || expanded) { root.classList.remove('jelly'); root.style.setProperty('--magnetic-x','0px'); }
}
function shortcutKeyLabel(key: string): string | null {
  if (/^[a-zA-Z0-9]$/.test(key)) return key.toUpperCase();
  if (key === ' ' || key === 'Spacebar') return 'Space';
  if (/^F(?:[1-9]|1\d|2[0-4])$/.test(key)) return key;
  return null;
}
async function copyText(text: string): Promise<void> {
  try { await navigator.clipboard.writeText(text); return; }
  catch {
    const area = document.createElement('textarea');
    area.value = text; area.style.position = 'fixed'; area.style.opacity = '0';
    document.body.append(area); area.select();
    const copied = document.execCommand('copy'); area.remove();
    if (!copied) throw new Error(t('无法写入剪贴板','Could not write to the clipboard'));
  }
}
function claudeStateLabel(status: ClaudeStatus | null): string {
  if (!status) return t('未启用','Disabled');
  if (status.state === 'listening') return `${t('监听中','Listening')} · 127.0.0.1:${status.port}`;
  if (status.state === 'starting') return t('正在启动','Starting');
  if (status.state === 'failed') return `${t('启动失败：','Failed: ')}${status.lastError || t('未知错误','Unknown error')}`;
  return t('未启用','Disabled');
}
/** 设置页每次重绘后同步原生监听状态，按钮只在 hook 已生成时可复制。 */
function captionLabel(): string {
  return captionStatusLabel(captionStatus, {
    idle: t('未启用','Disabled'),
    starting: t('正在启动','Starting'),
    running: t('监听中','Listening'),
    failed: t('启动失败','Failed'),
    chinese: t('中文','Chinese'),
    english: t('English','English'),
  });
}
function refreshCaptionStatus(): void {
  const label = document.querySelector<HTMLElement>('#caption-status');
  if (!label) return;
  label.textContent = native ? captionLabel() : t('仅 Windows 客户端提供','Windows client only');
  label.dataset.state = native ? captionStatus.state : 'failed';
  const restart = document.querySelector<HTMLButtonElement>('[data-action="caption-restart"]');
  if (restart) restart.disabled = !native || captionBusy;
}
function captionDeviceOptionMarkup(selected: string): string {
  const known = captionDevices.some(device => device.name === selected);
  return [
    `<option value="">${t('默认输出设备','Default output device')}</option>`,
    ...captionDevices.map(device => `<option value="${escape(device.name)}">${escape(device.name)}${device.isDefault ? ` · ${t('默认','default')}` : ''}</option>`),
    ...(selected && !known ? [`<option value="${escape(selected)}">${escape(selected)} · ${t('当前不可用','unavailable')}</option>`] : []),
  ].join('');
}
async function refreshCaptionDevices(): Promise<void> {
  if (!native || captionDevicesLoading) return;
  const select = document.querySelector<HTMLSelectElement>('#caption-device');
  if (!select) return;
  captionDevicesLoading = true;
  try {
    captionDevices = await bridge.captionDevices();
  } catch (error) {
    if (!captionDevices.length) toast(String(error));
  } finally {
    captionDevicesLoading = false;
    const current = document.querySelector<HTMLSelectElement>('#caption-device');
    if (!current) return;
    const selected = store().settings.captionDevice || '';
    current.innerHTML = captionDeviceOptionMarkup(selected);
    current.value = selected;
  }
}
async function startCaption(): Promise<void> {
  if (!native) throw new Error(t('实时字幕需要 Windows 客户端','Live captions require the Windows client'));
  if (captionBusy) return;
  captionBusy = true; refreshCaptionStatus();
  try {
    const locale = resolveCaptionLocale(store().settings.captionLanguage, navigator.language || '');
    captionStatus = await bridge.captionStart(locale, store().settings.captionDevice);
  } catch (error) {
    captionStatus = { ...captionStatus, state: 'failed', lastError: String(error), message: String(error) };
    throw error;
  } finally {
    captionBusy = false; refreshCaptionStatus(); updateClock();
  }
}
async function stopCaption(): Promise<void> {
  if (!native) return;
  captionBusy = true; refreshCaptionStatus();
  try { captionStatus = await bridge.captionStop(); }
  finally { captionBusy = false; refreshCaptionStatus(); syncActivity(); }
}
async function restartCaption(): Promise<void> {
  await stopCaption();
  await startCaption();
}
async function refreshClaudeStatus(): Promise<void> {
  const label = document.querySelector<HTMLElement>('#claude-status');
  const copy = document.querySelector<HTMLButtonElement>('#claude-copy-config');
  if (!label && !copy) return;
  if (!native) {
    if (label) { label.textContent = t('仅 Windows 客户端提供','Windows client only'); label.dataset.state = 'failed'; }
    if (copy) copy.disabled = true;
    return;
  }
  try { claudeStatus = await bridge.claudeStatus(); }
  catch (error) { claudeStatus = { state: 'failed', lastError: String(error), port: null, hookAvailable: false, hookConfig: null }; }
  if (label) { label.textContent = claudeStateLabel(claudeStatus); label.dataset.state = claudeStatus.state; }
  if (copy) { copy.disabled = !claudeStatus.hookConfig; copy.title = claudeStatus.hookConfig ? t('复制到剪贴板','Copy to clipboard') : t('请先开启接收并等待监听启动','Enable the receiver and wait for it to start'); }
}
function closeLayoutSaveRow(): void {
  const row = document.querySelector<HTMLElement>('[data-layout-save-row]');
  if (!row) return;
  row.hidden = true;
  const input = row.querySelector<HTMLInputElement>('input');
  if (input) input.value = '';
}
function beginShortcutRecording(): void {  recordingShortcut = true;
  const value = document.querySelector<HTMLElement>('#shortcut-value');
  if (value) { value.textContent = t('按下组合键…','Press a combination…'); value.classList.add('recording'); }
  document.querySelector('[data-action="shortcut-record"]')?.classList.add('recording');
}
function endShortcutRecording(message?: string): void {
  if (!recordingShortcut && !document.querySelector('.recording')) return;
  recordingShortcut = false;
  document.querySelector('[data-action="shortcut-record"]')?.classList.remove('recording');
  const value = document.querySelector<HTMLElement>('#shortcut-value');
  value?.classList.remove('recording');
  if (message) toast(message);
}
function protectedInteraction(): boolean {
  const active = document.activeElement as HTMLElement | null;
  return exitGate.pending || protectsPanel({ editing: !!active?.matches('input,textarea,[contenteditable]'), composing,
    selection: !!window.getSelection()?.toString(), menu: contextMenuOpen || !!active?.matches('select') || !!document.querySelector('dialog[open]') || nativeDialog,
    dragging: dragging || pillGesture.active || fileDragging || seeking, fileDrop: dropActive });
}
async function transitionPanel(open: boolean, byHover = false): Promise<void> {
  if (!open && protectedInteraction()) return;
  expanded = open; expandedByHover = open && byHover; panelActionAt = Date.now(); collapsePolicy.reset(); render(); await resizeWindow();
  if (open && !byHover) await bridge.focus();
}

function toast(message: string): void {
  const target = document.querySelector<HTMLElement>('#toast');  if (target) { target.textContent = t(message); target.hidden = false; clearTimeout(toastTimer); toastTimer = setTimeout(() => { target.hidden = true; }, 5500); }
}
async function perform(action: () => Promise<unknown> | unknown): Promise<void> {
  try { await action(); } catch (error) { toast(error instanceof Error ? error.message : String(error)); }
}
async function nativePicker<T>(choose: () => Promise<T>): Promise<T> { nativeDialog = true; try { return await choose(); } finally { nativeDialog = false; } }
async function persist(): Promise<void> { clearTimeout(saveTimer); saveTimer = undefined; await storage.save(); }
function scheduleSave(): void {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => { void persist().catch(() => {}); }, 350);
  const target = document.querySelector('#save-status'); if (target) target.textContent = t('有未保存修改');
}
function updateSaveStatus(): void {
  const status = document.querySelector<HTMLElement>('#save-status');
  if (status) {
    status.textContent = t(saveTimer && storage.state.kind !== 'error' && storage.state.kind !== 'blocked' ? t('有未保存修改') : storage.state.message);
    status.dataset.kind = storage.state.kind;
  }
  const retry = document.querySelector<HTMLButtonElement>('#retry-save');
  if (retry) retry.hidden = storage.state.kind !== 'error';
}
function empty(title: string, detail: string, action = ''): string {
  return html`<div class="empty"><div class="empty-orbit">${icon(view)}</div><strong>${t(title)}</strong><p>${t(detail)}</p>${action}</div>`;
}
function button(action: string, label: string, symbol = '', className = '', attrs = '', userLabel = false): string {
  return html`<button type="button" data-action="${action}" class="${className}" ${attrs}>${symbol ? icon(symbol) : ''}${userLabel ? label : t(label)}</button>`;
}
function renderLicenseGate(): string {
  const status = licenseStatus;
  const title = licenseStatusError ? t('授权状态不可用','License state unavailable')
    : status?.state === 'needsConnection' ? t('连接授权服务','Connect to licensing')
      : status?.state === 'invalid' ? t('授权不可用','License unavailable')
        : status?.state === 'expired' ? t('授权已到期','License expired') : t('需要授权','License required');
  const message = licenseStatusError || status?.message || t('请输入激活码继续使用 XNook。','Enter an activation code to continue using XNook.');
  return html`<section class="license-gate" aria-label="${title}"><div class="license-gate-card"><span class="license-badge">${t('XNook 授权','XNook licensing')}</span><h1>${title}</h1><p>${escape(message)}</p><div class="license-activate"><input id="license-code" maxlength="512" autocomplete="off" spellcheck="false" placeholder="${t('输入激活码','Enter activation code')}" aria-label="${t('激活码','Activation code')}"><button class="primary" data-action="license-activate">${t('激活','Activate')}</button>${status?.state === 'needsConnection' ? `<button class="subtle" data-action="license-connect">${t('联网重试','Retry online')}</button>` : ''}</div><small>${t('设备','Device')} <code>${escape(status?.deviceId || '—')}</code></small><p class="license-gate-help">${t('试用 7 天；官方构建 ¥9.9 买断，同一激活码最多绑定 3 台设备，可解绑换机。到期后本地数据保留，在此输入激活码即可继续。','7-day trial; the official build is ¥9.9 one-time, one code binds up to 3 devices and can be deactivated to move. Local data is kept after expiry; enter a code here to continue.')}</p></div></section>`;
}
function render(): void {
  closeContextMenu(false);
  if (licenseBlocked) {
    expanded = true; root.className = 'expanded'; root.dataset.view = 'settings';
    root.innerHTML = renderLicenseGate();
    mounted = true;
    return;
  }
  const oldScroll = root.dataset.view === view ? document.querySelector('#content')?.scrollTop || 0 : 0;
  mounted = true;
  applyVisualPreferences(); root.dataset.view = view;
  root.className = expanded ? 'expanded' : 'collapsed';
  root.innerHTML = html`<section class="island" aria-label="XNook 工具面板">
    <div class="pill" ${expanded ? 'hidden' : ''}>
      <button class="pill-open" data-action="expand" aria-label="展开 Nook">
        ${media.available && media.artwork ? html`<img class="pill-art" src="${escape(media.artwork)}" alt="${escape(media.title || '专辑封面')}">` : html`<span class="pill-art is-placeholder" aria-hidden="true">${icon('media')}</span>`}
        <span class="pill-spacer"></span>
        ${store().activeSession ? html`<i class="pill-dot" aria-hidden="true"></i>` : ''}
        ${(reduceMotion() ? '' : media.playing ? gifData : gifStill) ? html`<img class="pill-gif" src="${escape(media.playing ? gifData : gifStill)}" alt="自定义 GIF">` : html`<span class="pill-wave" aria-hidden="true"><i></i><i></i><i></i><i></i></span>`}
      </button>
    </div>
    <div class="pill-ticker" ${!expanded && tickerVisible() ? '' : 'hidden'}><span id="pill-ticker-text">${escape(activeTicker())}</span></div>
    <div class="panel" ${expanded ? '' : 'hidden'}>
      <header><div class="brand"><span class="brand-mark">${icon(store().settings.canvasPrimary ? 'canvas' : 'overview')}</span><b>Nook</b></div>
      <nav aria-label="工具导航"><select id="compact-nav" aria-label="${t('选择工具','Choose tool')}">${[...new Set([...visibleWidgets(),view])].map(item=>html`<option value="${item}" ${view===item?'selected':''}>${viewTitle(item)}</option>`).join('')}</select>${[...new Set([...visibleWidgets(), ...(view !== 'settings' ? [view] : [])])].map(v => button(`view:${v}`, viewTitle(v), v, view === v ? 'nav-button active' : 'nav-button', `aria-current="${view === v ? 'page' : 'false'}"`)).join('')}</nav>
      <span class="header-spacer" id="drag-handle" title="拖动窗口"></span>
      ${button('switch', '', 'link', 'icon-button peer-button', html`aria-label="切换到 XIsland" aria-describedby="peer-detail" title="${escape(peerActionDetail(peer))}" ${switching || !canSwitchPeer(peer) ? 'disabled' : ''}`)}
      ${button('view:settings', '', 'settings', 'icon-button', html`aria-label="打开设置"`)}${button('collapse', '', 'close', 'icon-button', html`aria-label="收起面板"`)}</header>
      ${!native ? html`<div class="preview-banner">浏览器开发预览 · 数据仅保存在此浏览器 · 系统功能需 Windows 客户端</div>` : ''}
      ${storage.blocked ? html`<div class="storage-block" role="alert">${escape(storage.state.message)}<p>原件受到保护，当前不可编辑。</p>${button('store-reload',t('重新读取'))}${button('store-recover',t('备份并恢复为空数据'))}</div>` : ''}
      <main id="content" tabindex="-1"><div id="content-inner">${renderView()}</div></main>
      <span id="save-status" role="status" hidden></span>${button('retry-save', t('重试保存'), '', 'text-button', 'id="retry-save" hidden')}
    </div><div id="toast" class="toast" role="status" hidden></div></section>`;
  updateSaveStatus(); updateSharedControls();
  contentObserver.disconnect(); const inner = document.querySelector('#content-inner'); if (inner) contentObserver.observe(inner); schedulePanelSize();
  const content = document.querySelector('#content'); if (content) content.scrollTop = oldScroll;
  const peerText = document.querySelector('#peer-detail'); if (peerText) peerText.textContent = peer.detail;
  updateClock();
  void refreshMediaAmbient();
  if (view === 'settings') { void refreshClaudeStatus(); refreshCaptionStatus(); void refreshCaptionDevices(); void refreshPeer(); }
}
function renderView(): string {
  if (view === 'overview') return renderOverview();
  if (view === 'canvas') return renderCanvas();
  if (view === 'media') return html`<div id="media-panel" class="ambient-surface" data-media-ambient>${renderMedia()}</div>`;
  if (view === 'calendar') return renderCalendar();
  if (view === 'notes') return renderNotes();
  if (view === 'files') return renderFiles();
  if (view === 'flow') return renderFlow();
  return renderSettings();
}
function renderOverview(): string {
  const selected = new Date(`${selectedDay}T12:00:00`), agenda = overviewEvents(events, selected);
  const recentNotes = searchNotes(store().notes, '').slice(0,4);
  const dates = Array.from({length:7},(_,i) => { const date = new Date(selected); date.setDate(date.getDate()+i-3); return date; });
  return html`<section class="overview-flow" aria-label="NookFlow">${store().activeSession ? renderSession(store().activeSession!,true) : renderStartForm(true)}</section>
    <div class="overview-grid">
    ${store().settings.enabledWidgets.includes('media') ? html`<section class="overview-card overview-tool ambient-surface" data-media-ambient data-widget="media" style="order:${store().settings.enabledWidgets.indexOf('media')}"><div class="overview-heading"><span class="card-label">正在播放</span>${button('view:media',t('查看全部','View all'),'arrow','text-button')}</div><strong id="overview-track">${escape(media.available ? media.title : t('等待音乐响起'))}</strong><small id="overview-artist">${escape(media.available ? media.artist : t('连接 Windows 系统媒体会话'))}</small><div id="overview-media-controls">${renderOverviewMediaControls()}</div></section>` : ''}
    ${store().settings.enabledWidgets.includes('calendar') ? html`<section class="overview-card overview-tool overview-calendar" data-widget="calendar" style="order:${store().settings.enabledWidgets.indexOf('calendar')}"><div class="overview-heading"><span class="card-label">${t('所选日日程','Selected day')}</span>${button('view:calendar',t('查看全部','View all'),'arrow','text-button')}</div><div class="overview-dates" aria-label="${t('选择日程日期','Choose agenda date')}">${dates.map(date=>button(`overview-day:${dayKey(date)}`,String(date.getDate()),'',`day ${dayKey(date)===selectedDay ? 'selected' : ''}`,`aria-label="${dayKey(date)}" aria-pressed="${dayKey(date)===selectedDay}"`)).join('')}</div><small>${selected.toLocaleDateString(locale(),{month:'long',day:'numeric',weekday:'short'})}</small><div class="overview-agenda">${agenda.length ? agenda.map(event=>renderEvent(event,true)).join('') : html`<p class="hint">${t(dayKey(new Date())===selectedDay && eventsForDay(events,selected).length ? '今天的日程已结束' : '这一天还没有日程',dayKey(new Date())===selectedDay && eventsForDay(events,selected).length ? 'Today’s events have ended' : 'No events on this day')}</p>`}</div>${selectedDay!==dayKey(new Date()) ? button('calendar-today',t('回到今天'),'','text-button') : ''}</section>` : ''}
    ${store().settings.enabledWidgets.includes('notes') ? html`<section class="overview-card overview-tool" data-widget="notes" style="order:${store().settings.enabledWidgets.indexOf('notes')}"><div class="overview-heading"><span class="card-label">随手记</span>${button('view:notes',t('查看全部','View all'),'arrow','text-button')}</div>${button('note-new',t('新建笔记'),'plus','subtle',editDisabled())}<div class="overview-list">${recentNotes.length ? recentNotes.map(note=>button('overview-note',escape(displayNoteTitle(note)),'notes','overview-item',`data-id="${escape(note.id)}"`,true)).join('') : html`<small>${t('你的笔记会出现在这里')}</small>`}</div></section>` : ''}
    ${store().settings.enabledWidgets.includes('files') ? html`<section class="overview-card overview-tool" data-widget="files" style="order:${store().settings.enabledWidgets.indexOf('files')}"><div class="overview-heading"><span class="card-label">文件架</span>${button('view:files',t('查看全部','View all'),'arrow','text-button')}</div>${button('files-add',t('添加文件'),'plus','subtle',editDisabled())}<div class="overview-list">${store().files.slice(0,4).map(file=>button('file-open',escape(file.name),'files','overview-item',`data-id="${escape(file.id)}" title="${escape(file.path)}"`,true)).join('') || html`<small>${t('文件架还是空的。','Your file shelf is empty.')}</small>`}</div></section>` : ''}
    </div>${renderRecentHistory()}`;
}
const canvasModuleMeta: Record<CanvasModuleId, { label: string; labelEn: string; icon: string; view: View }> = {
  media: { label: '媒体', labelEn: 'Media', icon: 'media', view: 'media' },
  calendar: { label: '日历', labelEn: 'Calendar', icon: 'calendar', view: 'calendar' },
  notes: { label: '笔记', labelEn: 'Notes', icon: 'notes', view: 'notes' },
  tray: { label: '文件托盘', labelEn: 'File tray', icon: 'files', view: 'files' },
  currentTask: { label: '当前任务', labelEn: 'Current task', icon: 'flow', view: 'flow' },
  recentTasks: { label: '最近任务', labelEn: 'Recent tasks', icon: 'flow', view: 'flow' },
};
function canvasCurrentLayout(): CanvasLayout { return canvasEditing && canvasDraft ? canvasDraft : store().panelLayout; }
function canvasSelectedItem(layout: CanvasLayout): CanvasPlacementLike | undefined { return layout.items.find(item => item.id === canvasSelected); }
type CanvasPlacementLike = CanvasLayout['items'][number];
function canvasGridStyle(item: CanvasPlacementLike): string {
  return `grid-column:${item.column + 1} / span ${item.columns};grid-row:${item.row + 1} / span ${item.rows}`;
}
function canvasModuleHeader(item: CanvasPlacementLike, editing: boolean): string {
  const meta = canvasModuleMeta[item.id];
  if (editing) {
    return html`<div class="canvas-module-head is-draggable" data-canvas-drag="${item.id}" title="${t('拖动移动模块','Drag to move this module')}"><span class="canvas-grip" aria-hidden="true">⠿</span>${icon(meta.icon)}<b>${t(meta.label, meta.labelEn)}</b><small>${item.columns} × ${item.rows}</small></div>`;
  }
  return html`<div class="canvas-module-head">${icon(meta.icon)}<b>${t(meta.label, meta.labelEn)}</b><span class="grow"></span>${button(`view:${meta.view}`, t('打开','Open'), 'arrow', 'text-button')}</div>`;
}
function renderCanvasModuleBody(id: CanvasModuleId): string {
  if (id === 'media') {
    if (!media.available) return html`<div class="canvas-placeholder">${icon('media')}<p>${t('等待音乐响起','Waiting for playback')}</p><small>${t('连接 Windows 系统媒体会话','Connect a Windows media session')}</small></div>`;
    return html`<div class="canvas-media">${media.artwork ? html`<img src="${escape(media.artwork)}" alt="${escape(media.title || '专辑封面')}" onerror="this.hidden=true">` : html`<span class="canvas-media-art">${icon('media')}</span>`}<div><strong>${escape(media.title || t('未知曲目'))}</strong><small>${escape(media.artist || t('未知艺术家'))}</small></div></div><div id="overview-media-controls">${renderOverviewMediaControls()}</div>`;
  }
  if (id === 'calendar') {
    const selected = new Date(`${selectedDay}T12:00:00`), agenda = overviewEvents(events, selected).slice(0, 3);
    const dates = Array.from({ length: 7 }, (_, index) => { const date = new Date(selected); date.setDate(date.getDate() + index - 3); return date; });
    return html`<div class="canvas-dates">${dates.map(date => button(`overview-day:${dayKey(date)}`, String(date.getDate()), '', `day ${dayKey(date) === selectedDay ? 'selected' : ''}`, `aria-label="${dayKey(date)}"`)).join('')}</div><div class="canvas-agenda">${agenda.length ? agenda.map(event => html`<div class="canvas-event"><span>${event.allDay ? t('全天','All day') : new Date(event.start).toLocaleTimeString(locale(), { hour: '2-digit', minute: '2-digit' })}</span><strong>${escape(event.title)}</strong></div>`).join('') : html`<p class="hint">${t('这一天还没有日程','No events on this day')}</p>`}</div>`;
  }
  if (id === 'notes') {
    const recent = searchNotes(store().notes, '').slice(0, 3);
    return html`<div class="canvas-list">${recent.length ? recent.map(note => button('overview-note', escape(displayNoteTitle(note)), 'notes', 'canvas-row', `data-id="${escape(note.id)}"`, true)).join('') : html`<p class="hint">${t('你的笔记会出现在这里','Your notes will appear here')}</p>`}</div>${button('note-new', t('新建笔记','New note'), 'plus', 'subtle', editDisabled())}`;
  }
  if (id === 'tray') {
    return html`<div class="canvas-list">${store().files.length ? store().files.slice(0, 3).map(file => button('file-open', escape(file.name), 'files', 'canvas-row', `data-id="${escape(file.id)}" title="${escape(file.path)}"`, true)).join('') : html`<p class="hint">${t('文件架还是空的','Your file shelf is empty')}</p>`}</div>${button('files-add', t('添加文件','Add file'), 'plus', 'subtle', editDisabled())}`;
  }
  if (id === 'currentTask') {
    const session = store().activeSession;
    if (!session) return html`<div class="canvas-session canvas-start">${renderStartForm(true)}</div>`;
    return html`<article class="canvas-session"><span class="card-label">${t('进行中','In progress')}</span><strong>${escape(session.title)}</strong><small><span data-elapsed></span></small>${session.scheduledEndAt ? html`<small>${t('计划结束 ','Ends ')}${dateTime(session.scheduledEndAt)}</small>` : ''}<div class="canvas-actions">${button('flow-end', t('结束任务','End task'), 'check', 'subtle', editDisabled())}${button('view:flow', t('打开 NookFlow','Open NookFlow'), 'arrow', 'text-button')}</div></article>`;
  }
  const items = historyPage(store().history, 0, Math.min(3, Math.max(1, store().settings.historyLimit))).items;
  return html`<div class="canvas-list">${items.length ? items.map(session => html`<button class="canvas-row" data-action="flow-history-detail" data-id="${escape(session.id)}"><strong>${escape(session.title)}</strong><small>${dateTime(session.startedAt)} · ${Math.max(1, Math.round((+new Date(session.endedAt!) - +new Date(session.startedAt)) / 60000))}${t(' 分钟',' min')}</small></button>`).join('') : html`<p class="hint">${t('完成的任务会留在这里','Completed tasks will appear here')}</p>`}</div>`;
}
function renderCanvasToolbar(layout: CanvasLayout): string {
  const item = canvasSelectedItem(layout);
  const hidden = layout.items.filter(candidate => !candidate.isVisible);
  return html`<section class="canvas-editor" aria-label="${t('画布布局编辑器','Canvas layout editor')}"><div class="canvas-editor-top"><b>${t('编辑画布','Edit canvas')}</b><span class="canvas-editor-state">${t(canvasDraft && canvasDraft.items.some((candidate, index) => JSON.stringify(candidate) !== JSON.stringify(store().panelLayout.items[index])) ? '未保存' : '未修改', canvasDraft ? 'Unsaved' : 'No edits')}</span><span class="grow"></span>${button('canvas-library-open', t('布局方案…','Layouts…'), '','text-button')}${button('canvas-default', t('恢复默认','Default'), '','text-button')}${button('canvas-cancel', t('取消'), '','subtle')}${button('canvas-save', t('保存布局','Save layout'), 'check','primary')}</div>
    <div class="canvas-editor-controls"><label>${t('组件','Module')}<select id="canvas-module">${canvasModuleIds.map(id => html`<option value="${id}" ${canvasSelected === id ? 'selected' : ''}>${t(canvasModuleMeta[id].label, canvasModuleMeta[id].labelEn)}${layout.items.find(candidate => candidate.id === id)?.isVisible ? '' : ` · ${t('已隐藏','Hidden')}`}</option>`).join('')}</select></label>
    <label>${t('宽度','Width')}<select id="canvas-width">${canvasAllowedColumns.map(value => html`<option value="${value}" ${item?.columns === value ? 'selected' : ''}>${value} / 12</option>`).join('')}</select></label>
    <label>${t('高度','Height')}<select id="canvas-height">${canvasAllowedRows.filter(value => value >= canvasMinimumRows[canvasSelected]).map(value => html`<option value="${value}" ${item?.rows === value ? 'selected' : ''}>${value} ${t('行','rows')}</option>`).join('')}</select></label>
    <label class="canvas-check"><input id="canvas-visible" type="checkbox" ${item?.isVisible ? 'checked' : ''}>${t('显示','Visible')}</label>
    <span class="canvas-nudge"><button data-action="canvas-nudge" data-dir="up" aria-label="${t('上移','Move up')}" ${item && item.row > 0 ? '' : 'disabled'}>↑</button><button data-action="canvas-nudge" data-dir="down" aria-label="${t('下移','Move down')}" ${item && item.row + item.rows < 64 ? '' : 'disabled'}>↓</button><button data-action="canvas-nudge" data-dir="left" aria-label="${t('左移','Move left')}" ${item && item.column > 0 ? '' : 'disabled'}>←</button><button data-action="canvas-nudge" data-dir="right" aria-label="${t('右移','Move right')}" ${item && item.column + item.columns < 12 ? '' : 'disabled'}>→</button></span></div>
    <p class="hint">${t('拖动卡片标题移动，拖右下角调整尺寸；工具栏也可微调。隐藏的模块不会占用画布。','Drag a card title to move it, drag the lower-right corner to resize, or use the toolbar. Hidden modules do not occupy the canvas.')}</p>
    ${hidden.length ? html`<div class="canvas-hidden">${hidden.map(candidate => button('canvas-show-module', t(canvasModuleMeta[candidate.id].label, canvasModuleMeta[candidate.id].labelEn), 'plus', 'text-button', `data-id="${candidate.id}"`)).join('')}</div>` : ''}</section>`;
}
function renderCanvasLibrary(layout: CanvasLayout): string {
  return html`<section class="canvas-library" aria-label="${t('布局方案库','Layout library')}"><div class="canvas-library-head"><b>${t('布局方案','Layout library')}</b><span class="grow"></span>${button('canvas-library-close','','close','icon-button',html`aria-label="${t('关闭布局方案库','Close layout library')}"`)}</div><p class="hint">${t('内置布局或已保存方案会载入当前编辑草稿；未在编辑时直接应用。','Built-in or saved layouts load into the current draft; outside editing they apply immediately.')}</p>
    <div class="canvas-library-section">${t('内置布局','Built-in layouts')}</div><div class="canvas-library-grid">${canvasTemplates.map(template => html`<button class="canvas-library-item" data-action="canvas-template" data-id="${template.id}"><b>${t(template.label, template.labelEn)}</b><small>${t(template.summary, template.summaryEn)}</small></button>`).join('')}</div>
    <div class="canvas-library-section">${t('我的布局','My layouts')} <span class="count-label">${store().panelLayoutProfiles.length} / 50</span></div>${store().panelLayoutProfiles.length ? html`<div class="canvas-profile-list">${store().panelLayoutProfiles.map(profile => html`<div class="canvas-profile">${canvasRenamingId === profile.id ? html`<input id="canvas-rename-name" maxlength="40" value="${escape(canvasRenamingDraft)}" aria-label="${t('新方案名称','New layout name')}"><button class="subtle" data-action="canvas-profile-rename-save" data-id="${escape(profile.id)}">${t('保存','Save')}</button><button class="text-button" data-action="canvas-profile-rename-cancel">${t('取消','Cancel')}</button>` : html`<button class="canvas-profile-name" data-action="canvas-profile-apply" data-id="${escape(profile.id)}"><b>${escape(profile.name)}</b><small>${profile.configuration.items.filter(candidate => candidate.isVisible).length} ${t('个组件','modules')}</small></button><span class="canvas-profile-tools">${button('canvas-profile-rename-start', t('改名'), '', 'text-button', `data-id="${escape(profile.id)}"`)}${button('canvas-profile-update', t('更新'), '', 'text-button', `data-id="${escape(profile.id)}"`)}${button('canvas-profile-delete','','close','icon-button',html`aria-label="${t('删除 ','Delete ')}${escape(profile.name)}" data-id="${escape(profile.id)}"`)}</span>`}</div>`).join('')}</div>` : html`<p class="hint">${t('将当前画布另存为方案，随时切换回来。','Save the current canvas as a layout and switch back anytime.')}</p>`}
    <div class="canvas-profile-save"><input id="canvas-profile-name" maxlength="40" placeholder="${t('方案名称','Layout name')}" aria-label="${t('方案名称','Layout name')}"><button class="subtle" data-action="canvas-profile-save">${t('另存当前布局','Save current layout')}</button></div>
    ${canvasLibraryError ? html`<p class="inline-error">${escape(canvasLibraryError)}</p>` : ''}</section>`;
}
function renderCanvas(): string {
  const layout = canvasCurrentLayout();
  const visible = layout.items.filter(item => item.isVisible).sort((left, right) => left.row - right.row || left.column - right.column || left.id.localeCompare(right.id));
  return html`<div class="canvas-page" data-canvas-page><div class="widget-header canvas-page-head">${icon('canvas')}<b>${store().settings.canvasPrimary ? t('主页','Home') : t('画布','Canvas')}</b><span class="grow"></span><span class="count-label">${visible.length} ${t('个组件','modules')}</span>${canvasEditing ? '' : button('canvas-edit', t('编辑布局','Edit layout'), 'settings', 'subtle')}${button('canvas-library-open', t('布局方案…','Layouts…'), '','text-button')}</div><p class="hint">${store().settings.canvasPrimary ? t('画布就是主面板：拖动、缩放并保存布局方案，详细工具从模块标题进入。','The canvas is the main panel: move, resize and save layouts; open full tools from module headers.') : t('12 列自由画布：拖动、缩放并保存为布局方案。','A free 12-column canvas: move, resize and save layouts.')}</p>
    ${canvasEditing ? renderCanvasToolbar(layout) : ''}${canvasLibraryOpen ? renderCanvasLibrary(layout) : ''}
    ${visible.length ? html`<div class="canvas-grid" data-canvas-grid>${visible.map(item => html`<section class="canvas-module${item.id === 'media' ? ' ambient-surface' : ''}${canvasEditing ? ' is-editing' : ''}${canvasEditing && canvasSelected === item.id ? ' is-selected' : ''}" data-module="${item.id}"${item.id === 'media' ? ' data-media-ambient' : ''} style="${canvasGridStyle(item)}">${canvasModuleHeader(item, canvasEditing)}<div class="canvas-module-body">${renderCanvasModuleBody(item.id)}</div>${canvasEditing ? html`<button class="canvas-resize" data-canvas-resize="${item.id}" aria-label="${t('调整 ','Resize ')}${t(canvasModuleMeta[item.id].label, canvasModuleMeta[item.id].labelEn)}"></button>` : ''}</section>`).join('')}</div>` : html`<div class="empty">${icon('canvas')}<strong>${t('画布上没有模块','No modules on the canvas')}</strong>${button('canvas-default', t('恢复默认布局','Restore default layout'),'','primary')}</div>`}</div>`;
}
function renderOverviewMediaControls(): string {
  const attributes = `data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}"`;
  return html`<div class="overview-transport">${button('media:previous','','previous','icon-button',`${attributes} aria-label="${t('上一首')}" ${media.available && media.sessionToken && media.canPrevious ? '' : 'disabled'}`)}${button('media:toggle','',media.playing ? 'pause' : 'play','play-button',`${attributes} aria-label="${t(media.playing ? '暂停' : '播放')}" ${media.available && media.sessionToken && media.canPlayPause ? '' : 'disabled'}`)}${button('media:next','','next','icon-button',`${attributes} aria-label="${t('下一首')}" ${media.available && media.sessionToken && media.canNext ? '' : 'disabled'}`)}<span class="mini-wave" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i></span></div>`;
}
function renderEvent(event: CalendarEvent, compact = false): string {
  const status = eventStatus(event), statusLabel = status==='ongoing' ? t('进行中','Ongoing') : status==='ended' ? t('已结束','Ended') : '';
  const source = store().calendars.find(source=>source.id===event.sourceId);
  return html`<article class="event ${compact ? 'compact-event' : ''}" data-event-status="${status}" style="--source-color:${calendarSourceColor(event.sourceId)}"><span class="event-time">${event.allDay ? t('全天') : new Date(event.start).toLocaleTimeString(locale(),{hour:'2-digit',minute:'2-digit'})}</span><div><strong>${escape(event.title)}</strong>${statusLabel ? html`<span class="event-status">${statusLabel}</span>` : ''}${source ? html`<small class="event-source">${escape(source.name)}</small>` : ''}${!compact && event.location ? html`<small>${escape(event.location)}</small>` : ''}${!compact ? html`<small>${t('至 ','Until ')}${event.allDay ? new Date(+new Date(event.end)-1).toLocaleDateString(locale()) : dateTime(event.end)}</small>${event.description ? html`<p class="event-description">${escape(event.description)}</p>` : ''}` : ''}${button('event-flow',t('开始专注'),'flow','text-button',`data-id="${escape(event.id)}"${editDisabled()}`)}</div></article>`;
}
function renderMedia(): string {
  return html`<div class="widget-header">${icon('media')}<b>${t('音乐')}</b><span class="grow"></span><label class="source-label" for="media-source-select">${t('播放器')}</label><select id="media-source-select" class="source-select" aria-label="播放器"${editDisabled()}>${renderSourceOptions()}</select></div><p id="media-source-status" class="hint media-source-status">${escape(sourceStatus())}</p><div id="media-content">${renderMediaContent()}</div>`;
}
function renderSourceOptions(): string {
  const preferred = mediaSelection.preferredSourceId;
  const options = [html`<option value=""${preferred === null ? ' selected' : ''}>自动选择</option>`];
  for (const source of media.sources) options.push(html`<option value="${escape(source.sourceId)}"${preferred === source.sourceId ? ' selected' : ''}>${escape(source.name || source.sourceId)}${source.playing ? ' · ' + t('正在播放') : ''}${source.isSystemCurrent ? ' · ' + t('系统当前') : ''}</option>`);
  if (preferred && !media.sources.some(source => source.sourceId === preferred)) options.push(html`<option value="${escape(preferred)}" selected>${escape(media.playerName || preferred)} · 离线</option>`);
  return options.join('');
}
function sourceStatus(): string {
  if (!native) return t('浏览器开发预览不连接系统播放器。');
  if (mediaSelection.preferredSourceId) return media.available ? `${t('已固定 ')}${media.playerName || t('所选播放器')}` : t('所选播放器暂不可用，将保留选择，不控制其他播放器。');
  return media.available ? `${t('自动选择')} · ${media.playerName || media.sourceId}` : t('自动优先正在播放的网易云音乐和 QQ 音乐。');
}
function renderMediaContent(): string {
  if (!media.available) {
    const fixed = mediaSelection.preferredSourceId !== null;
    return empty(fixed ? t('所选播放器暂未连接') : t('音乐，随你而来'), escape(media.error || t(fixed
      ? t('打开所选播放器并开始播放。连接恢复后会继续读取这个播放器，不会自动换到其他软件。')
      : t('打开网易云音乐、QQ 音乐或其他支持 Windows 系统媒体控制的播放器并开始播放。未公开媒体会话的客户端暂时无法检测。'))),
    fixed ? button('media-auto', t('回到自动选择'), '', 'subtle', editDisabled()) : '');
  }
  const artwork = media.artwork && /^(data:image\/(png|jpeg|webp|gif);base64,)/.test(media.artwork) ? html`<img src="${escape(media.artwork)}" alt="专辑封面">` : icon('media');
  return html`<div class="media-detail"><button class="album-art" data-action="media-open" data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}" aria-label="打开播放器" ${media.sessionToken ? '' : 'disabled'}>${artwork}</button><div class="track-info"><strong class="track-title">${escape(media.title || t('未知曲目'))}</strong><span class="track-album">${escape(media.album || '')}</span><span class="track-artist">${escape(media.artist || t('未知艺术家'))}</span></div></div>
    <div class="progress"><input id="media-seek" data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}" aria-label="播放进度" type="range" min="0" max="${media.duration || 1}" value="${mediaPosition(media) || 0}" step="0.1" ${media.sessionToken && media.canSeek && media.duration && media.position !== null ? '' : 'disabled'}><div><span id="media-position"></span><span>${formatTime(media.duration)}</span></div></div>
    ${media.error ? html`<p class="hint">${escape(media.error)}</p>` : ''}
    <div class="lyrics" id="lyrics" aria-label="歌词">${renderLyrics()}</div>
    <div class="transport">${button('media:previous', '', 'previous', 'icon-button', html`data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}" aria-label="上一首" ${media.sessionToken && media.canPrevious ? '' : 'disabled'}`)}${button('media:toggle', '', media.playing ? 'pause' : 'play', 'play-button', `data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}" aria-label="${media.playing ? t('暂停') : t('播放')}" ${media.sessionToken && media.canPlayPause ? '' : 'disabled'}`)}${button('media:next', '', 'next', 'icon-button', html`data-source-id="${escape(media.sourceId)}" data-session-token="${escape(media.sessionToken || '')}" aria-label="下一首" ${media.sessionToken && media.canNext ? '' : 'disabled'}`)}</div>`;
}
function renderLyrics(): string {
  if (!store().settings.lyricsEnabled) return html`<p class="muted">歌词已关闭，可在设置中开启。</p>`;
  if (!lyrics) return html`<p class="muted">${escape(lyricStatus || t('没有找到匹配歌词'))}</p>`;
  if (lyrics.instrumental) return html`<p class="muted">纯音乐 · 让旋律自己说话</p>`;
  if (!lyrics.lines.length) return html`<p class="plain-lyrics">${escape(lyrics.plain || t('暂无歌词'))}</p>`;
  return lyrics.lines.map((line, i) => html`<p data-lyric="${i}">${escape(line.text || '♪')}</p>`).join('');
}
function renderCalendar(): string {
  const days = visibleDates(month), items = eventsForDay(events,new Date(`${selectedDay}T12:00:00`));
  return html`<div class="widget-header">${icon('calendar')}<b>${t('日历')}</b><span class="grow"></span>${button('calendar-default',t('打开日历'),'','text-button')}${button('calendar-import',t('导入 .ics'),'plus','subtle',editDisabled())}</div><input id="ics-input" type="file" accept=".ics,text/calendar" hidden>
    <div class="calendar-subscribe"><input id="calendar-url" type="url" autocomplete="off" spellcheck="false" placeholder="${t('https://…/calendar.ics（账户发布的订阅地址）','https://…/calendar.ics (published account feed)')}" aria-label="${t('日历订阅地址','Calendar subscription URL')}"${editDisabled()}><button class="subtle" data-action="calendar-url-subscribe"${editDisabled()}>${t('订阅','Subscribe')}</button></div>
    <p class="hint calendar-subscribe-hint">${t('只接受 HTTPS 地址，不跟随重定向；Windows Calendar/Outlook 账户可在网页端发布 ICS 后把最终地址粘贴到这里。','HTTPS only, no redirects; publish an ICS feed from Windows Calendar/Outlook on the web, then paste its final URL here.')}</p>
    <div class="calendar-layout"><div class="month-panel"><div class="month-heading">${button('month:-1','‹','','icon-button',html`aria-label="上个月"`)}<b>${month.toLocaleDateString(locale(),{year:'numeric',month:'long'})}</b>${button('month:1','›','','icon-button',html`aria-label="下个月"`)}</div><div class="calendar-grid">${(language()==='zh' ? ['一','二','三','四','五','六','日'] : ['M','T','W','T','F','S','S']).map(day=>html`<small>${day}</small>`).join('')}${days.map(date=>html`<button data-action="day:${dayKey(date)}" aria-label="${dayKey(date)}" aria-pressed="${dayKey(date)===selectedDay}" class="day ${date.getMonth()!==month.getMonth() ? 'outside' : ''} ${dayKey(date)===selectedDay ? 'selected' : ''} ${dayKey(date)===dayKey(new Date()) ? 'today-day' : ''}">${date.getDate()}${eventsForDay(events,date).length ? '<i></i>' : ''}</button>`).join('')}</div>${button('calendar-today',t('回到今天'),'','text-button')}</div>
    <div class="agenda"><div class="agenda-date"><b>${formatAgendaDate(selectedDay)}</b><span class="agenda-weekday">${formatAgendaWeekday(selectedDay)}</span></div>${items.length ? items.map(event=>renderEvent(event)).join('') : html`<div class="agenda-empty">这一天还没有日程<br><span>给自己一点自由的时间。</span></div>`}</div></div>
    ${calendarErrors.map(error=>html`<p class="inline-error">${escape(error)}</p>`).join('')}${calendarWarnings.map(warning=>html`<p class="hint">${escape(warning)}</p>`).join('')}
    <div class="source-list">${store().calendars.map(source=>html`<div><span>${icon('calendar')}${escape(source.name)}<small>${source.path.startsWith('https://') ? t('HTTPS 订阅','HTTPS subscription') : `${dateTime(source.importedAt)} ${t('导入','imported')}`}</small></span>${button('calendar-refresh',t('刷新'),'','text-button',`data-id="${escape(source.id)}"${editDisabled()}`)}${button('calendar-open',t('打开'),'','text-button',`data-id="${escape(source.id)}"`)}${button('calendar-remove',t('移除'),'','text-button danger',`data-id="${escape(source.id)}"${editDisabled()}`)}</div>`).join('')}</div>${!store().calendars.length ? html`<p class="hint">${t('读取本地 .ics，或订阅账户发布的 HTTPS ICS 地址；重新导入同一地址会更新日程。','Read a local .ics file, or subscribe to an HTTPS ICS feed published by your account; re-importing the same address updates events.')}</p>` : ''}`;
}
function renderNotes(): string {
  const filtered = searchNotes(store().notes, search), note = store().notes.find(n => n.id === selectedNote);
  return html`<div class="widget-header">${icon('notes')}<b>${t('笔记')}</b><span class="grow"></span>${button('note-new', t('新建笔记'), 'plus', 'subtle', editDisabled())}</div>
    <div class="notes-layout"><aside class="note-sidebar"><input type="search" id="note-search" placeholder="搜索笔记…" aria-label="搜索笔记" value="${escape(search)}"><div id="note-list">${renderNoteList(filtered)}</div></aside><div class="note-editor">${note ? html`<input id="note-title" value="${escape(note.title)}" placeholder="未命名笔记" aria-label="笔记标题" maxlength="200"${editDisabled()}><textarea id="note-content" placeholder="从这里开始写…" aria-label="笔记内容" spellcheck="false"${editDisabled()}>${escape(note.content)}</textarea><div class="editor-toolbar"><span id="note-length">${note.content.length}${t(' 字', ' characters')}</span>${button('note-export-md', t('导出 Markdown'), '', 'text-button')}${button('note-export-txt', 'TXT', '', 'text-button')}${store().activeSession ? button('note-link', t('关联任务'), 'link', 'text-button', editDisabled()) : ''}${button('note-delete', t('删除'), '', 'text-button danger', editDisabled())}</div>` : empty(t('留下一个想法'), store().notes.length ? t('选择一篇笔记，继续上次的思路。') : t('笔记自动保存到本机，支持 Markdown 原文导出。'), button('note-new', t('写第一篇笔记'), 'plus', 'primary', editDisabled()))}</div></div>
    ${deleted ? html`<div class="undo-bar">已删除「${escape(displayNoteTitle(deleted))}」${button('note-undo', t('撤销删除'), '', 'text-button', editDisabled())}</div>` : ''}`;
}
function renderNoteList(notes: Note[]): string {
  return notes.length ? notes.map(n => html`<button class="note-item ${n.id === selectedNote ? 'selected' : ''}" data-action="note-select" data-id="${escape(n.id)}"><strong>${escape(displayNoteTitle(n))}</strong><span>${escape(n.content.replace(/\n/g, ' ').slice(0, 65) || t('还没有内容'))}</span><small>${dateTime(n.updatedAt)}</small></button>`).join('') : html`<p class="hint">${t(search ? t('没有匹配的笔记') : t('你的笔记会出现在这里'))}</p>`;
}
function renderFiles(): string {
  return html`<div class="widget-header">${icon('files')}<b>${t('文件架')}</b><span class="grow"></span>${button('files-refresh',t('刷新文件状态','Refresh files'),'','text-button',fileStatusBusy ? 'disabled' : '')}${button('files-add', t('添加文件'), 'plus', 'subtle', editDisabled())}</div>
    <div class="drop-zone"><span>${icon('files')}</span><b>把文件拖到岛上</b><small>保留原位置，随时打开或定位文件</small></div>
    ${fileStatusError ? html`<p class="inline-error">${escape(fileStatusError)}</p>` : ''}<div class="file-list">${store().files.map(f => { const status=fileStatuses.get(f.path.toLocaleLowerCase()); return html`<article class="file-row" data-file-id="${escape(f.id)}" data-available="${status?.available ?? 'unknown'}"><div class="file-symbol">${icon(f.isDirectory ? 'files' : 'notes')}</div><div class="grow"><strong title="${escape(f.path)}">${escape(f.name)}</strong><small>${escape(f.path)}</small><small class="file-status">${status ? status.available ? (status.isDirectory ? t('文件夹','Folder') : formatFileSize(status.sizeBytes)) : escape(status.error || t('文件暂不可用','File unavailable')) : t(native ? '正在检查文件…' : '浏览器无法验证本地路径',native ? 'Checking file…' : 'Local paths cannot be checked in the preview')}</small></div>${button('file-open', t('打开'), '', 'subtle', `data-id="${escape(f.id)}"`)}${button('file-copy', t('复制文件'), '', 'text-button', `data-id="${escape(f.id)}"`)}${button('file-drag', t('拖出文件'), '', 'text-button', `data-drag-file="${escape(f.id)}"`)}${button('file-reveal', t('定位'), '', 'text-button', `data-id="${escape(f.id)}"`)}${button('file-remove', '', 'close', 'icon-button', html`aria-label="移除 ${escape(f.name)}" data-id="${escape(f.id)}"${editDisabled()}`)}</article>`; }).join('')}</div><p class="hint">${t(store().files.length ? t('移除文件引用不会删除磁盘原文件。任务历史保留独立文件快照。') : t('文件架还是空的。添加文件后，这里就是你的临时工作台。'))}</p>`;
}
async function refreshFileStatuses(): Promise<void> {
  if (!native) return;
  if (fileStatusBusy) { fileStatusRefreshRequested=true; return; }
  fileStatusRefreshRequested=false;
  fileStatusBusy=true; const revision=++fileStatusRevision;
  try {
    const statuses=await bridge.fileStatuses(store().files.map(file=>file.path));
    if (revision!==fileStatusRevision) return;
    fileStatuses=fileStatusMap(statuses); fileStatusError='';
  } catch (error) { if (revision===fileStatusRevision) fileStatusError=String(error); }
  finally {
    fileStatusBusy=false;
    if (view==='files' && !fileDragging && !composing && !exitGate.pending) render();
    if (fileStatusRefreshRequested) void refreshFileStatuses();
  }
}
function renderSession(session: FlowSession, active: boolean, detail = false): string {
  return html`<article class="session-card ${active ? 'session-active' : ''}"><div class="session-heading"><span class="card-icon green">${icon('flow')}</span><div class="grow"><h2>${escape(session.title)}</h2><small>${active ? html`<span data-elapsed></span> · 进行中` : `${dateTime(session.startedAt)} · ${Math.max(1, Math.round((+new Date(session.endedAt!) - +new Date(session.startedAt)) / 60000))}${t(' 分钟', ' min')}`}</small></div>${active ? button('flow-end', t('结束任务'), 'check', 'subtle', editDisabled()) : button('flow-resume', t('再次开始'), '', 'text-button', `data-id="${escape(session.id)}"${editDisabled()}`)}</div>
    ${!active ? html`<div class="session-times"><small>${t('开始：','Started: ')}${new Date(session.startedAt).toLocaleString(locale())}</small><small>${t('结束：','Ended: ')}${new Date(session.endedAt!).toLocaleString(locale())}</small></div>${detail ? '' : button('flow-history-detail',t('查看详情','View details'),'arrow','text-button',`data-id="${escape(session.id)}"`)}${button('flow-history-delete',t('删除任务记录','Delete task record'),'','text-button danger',`data-id="${escape(session.id)}"${editDisabled()}`)}` : ''}
    ${session.scheduledEndAt ? html`<p class="hint">计划结束 ${dateTime(session.scheduledEndAt)}</p>` : ''}
    <div class="session-links">${session.linkedNote ? button('flow-note-open', escape(session.linkedNote.title), 'notes', 'attachment', `data-id="${escape(session.id)}"`, true) : ''}${session.linkedFiles.map((f, i) => button('flow-file-open', escape(f.name), 'files', 'attachment', `data-session="${escape(session.id)}" data-index="${i}"`, true)).join('')}</div>
    ${active ? html`<div class="session-actions">${button('flow-note', session.linkedNote ? t('打开任务笔记') : t('创建任务笔记'), 'notes', 'text-button', editDisabled())}${button('flow-files', t('关联文件架'), 'link', 'text-button', editDisabled())}</div>` : ''}</article>`;
}
function renderStartForm(compact = false): string {
  return html`<form id="flow-start-form" class="start-flow ${compact ? 'compact-start' : ''}">${compact ? '' : html`<span class="focus-symbol">${icon('flow')}</span>`}<label for="flow-title">现在，想专注什么？</label><div><input id="flow-title" placeholder="例如：完成项目方案" value="${escape(flowDraft)}" maxlength="200"${editDisabled()}><button type="submit" class="primary"${editDisabled()}>开始专注</button></div>${compact ? '' : html`<p>从日历启动，或在这里开始一个新任务。</p>`}</form>`;
}
function renderRecentHistory(): string {
  if (!store().settings.showHistory) return '';
  const items = historyPage(store().history,0,store().settings.historyLimit).items;
  return html`<div class="overview-heading history-label"><h3>${t('最近任务','Recent tasks')}</h3>${button('flow-history',t('全部历史','All history'),'arrow','text-button')}</div>${items.length ? items.map(session=>renderSession(session,false)).join('') : html`<p class="hint">完成的任务会留在这里，笔记和文件关联也会一起保存。</p>`}`;
}
function renderFlow(): string {
  const heading = selectedHistory ? t('任务详情','Task details') : allHistory ? t('全部历史','All history') : 'NookFlow';
  const title = html`<div class="widget-header">${icon('flow')}<b>${heading}</b><span class="grow"></span><span class="count-label">${store().history.length}${t(' 次完成',' completed')}</span></div>`;
  if (selectedHistory) {
    const session = store().history.find(item=>item.id===selectedHistory);
    return title + button('flow-history-back',t('返回任务列表','Back to tasks'),'','text-button') + (session ? renderSession(session,false,true) : html`<p class="hint">${t('任务记录不存在')}</p>`);
  }
  if (allHistory) {
    const page = historyPage(store().history,historyPageIndex,20); historyPageIndex = page.page;
    return title + button('flow-history-close',t('返回当前任务','Back to current task'),'','text-button') + html`<div class="history-pages">${button('history-page:-1',t('上一页','Previous page'),'','subtle',page.page===0 ? 'disabled' : '')}<span>${page.page+1} / ${page.pageCount}</span>${button('history-page:1',t('下一页','Next page'),'','subtle',page.page+1>=page.pageCount ? 'disabled' : '')}</div>${page.items.length ? page.items.map(session=>renderSession(session,false)).join('') : html`<p class="hint">${t('还没有完成的任务','No completed tasks yet')}</p>`}`;
  }
  return title + (store().activeSession ? renderSession(store().activeSession!,true) : renderStartForm()) + (store().settings.showHistory ? renderRecentHistory() : button('flow-history',t('全部历史','All history'),'arrow','text-button'));
}
function renderSettings(): string {
  return settingsView(store().settings, sharedPreferences, gifs, updateStatus, storage.blocked, sharedReady, lastBackupPath, captionDevices, licenseStatus);
}

function calendarRange(): { from: Date; to: Date } {
  const grid=visibleDates(month), selected=new Date(`${selectedDay}T00:00:00`), selectedEnd=new Date(selected);
  selectedEnd.setDate(selectedEnd.getDate()+1);
  const gridEnd=new Date(grid[grid.length-1]); gridEnd.setDate(gridEnd.getDate()+1);
  return { from: new Date(Math.min(+grid[0], +selected, Date.now() - 86400000)),
    to: new Date(Math.max(+gridEnd, +selectedEnd, Date.now() + 90 * 86400000)) };
}
const calendarSnapshot = (): CalendarSource[] => store().calendars.map(source => ({ ...source }));
function calendarSourcesCurrent(snapshot: readonly CalendarSource[]): boolean {
  return snapshot.length === store().calendars.length && snapshot.every((source, index) => {
    const current = store().calendars[index];
    return current.id === source.id && current.path === source.path && current.content === source.content
      && current.name === source.name && current.importedAt === source.importedAt;
  });
}
async function refreshEvents(): Promise<boolean> {
  const generation = ++calendarGeneration, currentStore = store(), sources = calendarSnapshot();
  calendarController?.abort(); calendarController = new AbortController();
  const controller = calendarController, { from, to } = calendarRange();
  events = []; calendarWarnings = []; calendarErrors = [];
  const current = (): boolean => generation === calendarGeneration && store() === currentStore && calendarSourcesCurrent(sources);
  if (!sources.length) return true;
  try {
    const result = await calendarClient.expand(sources, from, to, controller.signal);
    if (!current()) return false;
    events = result.events; calendarWarnings = result.warnings; calendarErrors = result.errors;
  } catch (error) {
    if (!current() || controller.signal.aborted) return false;
    calendarErrors = [error instanceof Error ? error.message : String(error)];
  } finally { if (calendarController === controller) calendarController = null; }
  return true;
}
async function importCalendar(file: CalendarFile): Promise<void> {
  ensureEditing();
  const generation = ++calendarImportGeneration, currentStore = store(), before = calendarSnapshot();
  calendarImportController?.abort(); calendarImportController = new AbortController();
  const controller = calendarImportController;
  const existing = before.find(c => c.path.toLocaleLowerCase() === file.path.toLocaleLowerCase());
  const source = { ...file, id: existing?.id || crypto.randomUUID(), importedAt: new Date().toISOString() };
  const candidates = existing ? before.map(item => item.id === existing.id ? source : item) : [...before, source];
  try {
    const { from, to } = calendarRange();
    const result = await calendarClient.expand(candidates, from, to, controller.signal);
    if (generation !== calendarImportGeneration || store() !== currentStore || !calendarSourcesCurrent(before)) return;
    ensureEditing();
    if (storage.blocked) throw new Error(t('存储受保护'));
    if (result.errors.length) throw new Error(result.errors.join('\n'));
    storage.mutate(candidate => { candidate.calendars = candidates; });
    refreshScheduler.cancel();
    void refreshCalendarView();
    if (view === 'calendar' || view === 'overview') render();
    await persist(); toast(t('日历已导入'));
  } catch (error) { if (!controller.signal.aborted) throw error; }
  finally { if (calendarImportController === controller) calendarImportController = null; }
}
function canvasFirstVisible(layout: CanvasLayout): CanvasModuleId {
  return layout.items.filter(item => item.isVisible).sort((a, b) => a.row - b.row || a.column - b.column)[0]?.id ?? 'media';
}
function saveCanvasDraft(): Promise<void> {
  if (!canvasDraft) return Promise.resolve();
  return (async () => {
    const layout = normalizeCanvasLayout(canvasDraft);
    const error = canvasLayoutError(layout);
    if (error) throw new Error(error);
    storage.mutate(candidate => { candidate.panelLayout = layout; });
    canvasDraft = null; canvasEditing = false; canvasLibraryOpen = false; canvasLibraryError = '';
    render();
    await persist(); toast(t('画布布局已保存','Canvas layout saved'));
  })();
}
async function loadCanvasLayout(layout: CanvasLayout): Promise<void> {
  if (!isValidCanvasLayout(layout)) throw new Error(t('布局配置无效','The layout configuration is invalid'));
  const clean = structuredClone(layout);
  if (canvasEditing) { canvasDraft = clean; canvasSelected = canvasFirstVisible(clean); canvasLibraryOpen = false; canvasLibraryError = ''; render(); return; }
  storage.mutate(candidate => { candidate.panelLayout = clean; });
  canvasSelected = canvasFirstVisible(clean);
  canvasLibraryOpen = false; canvasLibraryError = '';
  render(); await persist();
}
async function selectView(next: View): Promise<void> {
  if (next !== 'canvas' && canvasEditing) { canvasEditing = false; canvasDraft = null; canvasLibraryOpen = false; canvasLibraryError = ''; toast(t('未保存的画布修改已放弃','Unsaved canvas changes were discarded')); }
  view = next; expanded = true; expandedByHover = false; panelActionAt = Date.now();
  if (view === 'notes' && !selectedNote) selectedNote = searchNotes(store().notes, '')[0]?.id || null;
  if (view === 'calendar') void refreshCalendarView();
  render(); await resizeWindow(); await bridge.focus();
  if (view === 'settings') { void refreshGifs(); void refreshSharedPreferences(); }
  if (view === 'files') void refreshFileStatuses();
}
async function switchIsland(): Promise<void> {
  if (switching) return;
  if (!canSwitchPeer(peer)) { toast(peerActionDetail(peer)); await refreshPeer(); return; }
  switching = true;
  for (const b of document.querySelectorAll<HTMLButtonElement>('[data-action="switch"]')) b.disabled = true;
  try { if (!storage.blocked) { if (saveTimer) await persist(); await storage.flush(); } await bridge.switch(); }
  finally { switching = false; await refreshPeer(); }
}
async function refreshPeer(): Promise<void> {
  try { peer = await bridge.peer(); } catch (error) { peer = { installed: false, running: false, compatible: false, detail: String(error) }; }
  const detail = peerActionDetail(peer), disabled = switching || !canSwitchPeer(peer);
  for (const b of document.querySelectorAll<HTMLElement>('[data-action="switch"]')) {
    b.title = detail;
    b.setAttribute('aria-disabled', String(disabled));
    if (b instanceof HTMLButtonElement) b.disabled = disabled;
  }
  const target = document.querySelector('#peer-detail'); if (target) target.textContent = peer.detail;
}
const displayNoteTitle = (note: Pick<Note, 'title' | 'content'>): string => note.title.trim() || note.content.trim() ? noteTitle(note) : t('未命名笔记');
const currentNote = (): Note | undefined => store().notes.find(n => n.id === selectedNote);
function sessionById(id?: string): FlowSession | undefined { return store().activeSession?.id === id ? store().activeSession! : store().history.find(s => s.id === id); }
async function openSessionNote(session: FlowSession): Promise<void> {
  if (!session.linkedNote) return;
  const existing = store().notes.some(note=>note.id===session.linkedNote!.id);
  if (!existing && storage.blocked) throw new Error(t('存储受保护，暂时无法恢复笔记快照'));
  selectedNote = existing ? openLinkedNote(store(), session.id).id : storage.mutate(candidate => openLinkedNote(candidate,session.id)).id;
  if (!existing) { await persist(); toast(t('已从任务快照恢复一份笔记')); }
  await selectView('notes');
}
async function action(name: string, element: HTMLElement): Promise<void> {
  ensureEditing();
  panelActionAt = Date.now();
  if (name === 'confirm-action') { const confirmed = confirmationAction; closeConfirmation(); if (confirmed) await confirmed(); return; }
  if (name === 'cancel-action') { closeConfirmation(); return; }
  if (name === 'safe-exit') { await beginExit(); return; }
  if (name === 'files-refresh') { await refreshFileStatuses(); return; }
  if (name === 'flow-history') { allHistory=true; historyPageIndex=0; selectedHistory=null; await selectView('flow'); return; }
  if (name === 'flow-history-close') { allHistory=false; selectedHistory=null; render(); return; }
  if (name === 'flow-history-back') { selectedHistory=null; render(); return; }
  if (name === 'flow-history-detail') { selectedHistory=element.dataset.id || null; await selectView('flow'); return; }
  if (name.startsWith('history-page:')) { historyPageIndex+=Number(name.slice(13)); render(); document.querySelector('#content')?.scrollTo(0,0); return; }
  if (name === 'overview-note') { selectedNote=element.dataset.id || null; search=''; await selectView('notes'); return; }
  if (name.startsWith('overview-day:')) { selectedDay=name.slice(13); const date=new Date(`${selectedDay}T12:00:00`); month=new Date(date.getFullYear(),date.getMonth(),1); void refreshCalendarView(); render(); return; }
  if (name === 'store-reload') {
    if (!storage.blocked && saveTimer) await persist();
    if (!storage.blocked && storage.state.kind === 'error') throw new Error(t('请先保存当前草稿，再重新读取','Save the current draft before reloading'));
    await preferenceQueue; await storage.flush().catch(error => { if (!storage.blocked) throw error; });
    await storage.load(); selectedNote = null; refreshScheduler.cancel(); fileStatuses.clear(); fileStatusRevision++;
    mediaSelection.select(store().settings.preferredMediaSourceId); media = mediaSelection.snapshot;
    lyricController.cancel(); mediaKey = ''; lyrics = null;
    void refreshCalendarView(); render(); await applyAllPreferences(); await pollMedia(); return;
  }
  if (name === 'store-backup') {
    if (!lastBackupPath) return;
    if (native) await bridge.reveal(lastBackupPath);
    else toast(`${t('备份保存在此浏览器的隔离存储中：','The backup is in this browser’s isolated local storage: ')}${lastBackupPath}`);
    return;
  }
  if (name === 'store-recover') {
    await confirmAction(t('确认备份并恢复为空数据？'), t('将先备份原始数据，再创建空数据。原文件不会被直接覆盖。'), async () => {
      await preferenceQueue;
      if (!storage.blocked) { await persist(); await storage.flush(); }
      const result = await bridge.recover(JSON.stringify(emptyStore()));
      lastBackupPath = result.backupPath;
      clearTimeout(saveTimer); saveTimer = undefined; await storage.load(); selectedNote = null; deleted = null; flowDraft = ''; fileStatuses.clear(); fileStatusRevision++;
      refreshScheduler.cancel(); mediaSelection.select(store().settings.preferredMediaSourceId); media = mediaSelection.snapshot;
      lyricController.cancel(); mediaKey = ''; lyrics = null;
      void refreshCalendarView(); render(); await applyAllPreferences(); toast(`${t('原件备份位置：','Original backup: ')}${result.backupPath}`);
    }); return;
  }
  if (name === 'updates-check') { updateStatus = await bridge.updates(true); if (view === 'settings') render(); return; }
  if (name === 'caption-restart') { await restartCaption(); return; }
  if (name === 'canvas-edit') {
    if (storage.blocked) throw new Error(t('存储受保护'));
    canvasDraft = structuredClone(store().panelLayout);
    canvasEditing = true; canvasLibraryOpen = false; canvasLibraryError = '';
    canvasSelected = canvasFirstVisible(canvasDraft); render(); return;
  }
  if (name === 'canvas-save') { await saveCanvasDraft(); return; }
  if (name === 'canvas-cancel') {
    canvasEditing = false; canvasDraft = null; canvasLibraryOpen = false; canvasLibraryError = '';
    render(); return;
  }
  if (name === 'canvas-default') {
    const layout = defaultCanvasLayout();
    if (canvasEditing) { canvasDraft = layout; canvasSelected = canvasFirstVisible(layout); canvasLibraryOpen = false; render(); }
    else await loadCanvasLayout(layout);
    return;
  }
  if (name === 'canvas-nudge') {
    if (!canvasEditing || !canvasDraft) return;
    const item = canvasSelectedItem(canvasDraft); if (!item) return;
    const direction = element.dataset.dir;
    const column = item.column + (direction === 'left' ? -1 : direction === 'right' ? 1 : 0);
    const row = item.row + (direction === 'up' ? -1 : direction === 'down' ? 1 : 0);
    canvasDraft = moveCanvasModule(canvasDraft, item.id, column, row); canvasSelected = item.id; render(); return;
  }
  if (name === 'canvas-show-module') {
    if (!canvasEditing || !canvasDraft) return;
    const id = element.dataset.id as CanvasModuleId;
    canvasDraft = setCanvasModuleVisible(canvasDraft, id, true); canvasSelected = id; render(); return;
  }
  if (name === 'canvas-library-open') {
    canvasLibraryOpen = true; canvasLibraryError = ''; render(); return;
  }
  if (name === 'canvas-library-close') { canvasLibraryOpen = false; canvasLibraryError = ''; render(); return; }
  if (name === 'canvas-template') {
    const template = canvasTemplates.find(candidate => candidate.id === element.dataset.id);
    if (!template) return;
    if (canvasEditing && canvasDraft) { canvasDraft = canvasTemplateLayout(template.id); canvasSelected = canvasFirstVisible(canvasDraft); canvasLibraryOpen = false; render(); }
    else await loadCanvasLayout(canvasTemplateLayout(template.id));
    return;
  }
  if (name === 'canvas-profile-save') {
    const input = document.querySelector<HTMLInputElement>('#canvas-profile-name');
    if (!input) return;
    const layout = normalizeCanvasLayout(canvasCurrentLayout());
    const fallback = `${t('画布方案','Canvas layout')} ${store().panelLayoutProfiles.length + 1}`;
    const profiles = saveCanvasProfile(store().panelLayoutProfiles, input.value.trim() || fallback, layout, crypto.randomUUID());
    storage.mutate(candidate => { candidate.panelLayoutProfiles = profiles; });
    canvasLibraryError = ''; canvasRenamingId = null; render(); await persist(); toast(t('布局方案已保存','Layout saved')); return;
  }
  if (name === 'canvas-profile-rename-start') {
    const profile = store().panelLayoutProfiles.find(candidate => candidate.id === element.dataset.id);
    if (!profile) return;
    canvasRenamingId = profile.id; canvasRenamingDraft = profile.name; render();
    document.querySelector<HTMLInputElement>('#canvas-rename-name')?.focus(); return;
  }
  if (name === 'canvas-profile-rename-cancel') { canvasRenamingId = null; canvasRenamingDraft = ''; render(); return; }
  if (name === 'canvas-profile-rename-save') {
    const profile = store().panelLayoutProfiles.find(candidate => candidate.id === element.dataset.id);
    const input = document.querySelector<HTMLInputElement>('#canvas-rename-name');
    if (!profile || !input) return;
    const error = canvasProfileNameError(input.value, store().panelLayoutProfiles, profile.id);
    if (error) { canvasLibraryError = error; render(); return; }
    storage.mutate(candidate => {
      const target = candidate.panelLayoutProfiles.find(item => item.id === profile.id);
      if (target) target.name = input.value.trim();
    });
    canvasRenamingId = null; canvasRenamingDraft = ''; canvasLibraryError = ''; render(); await persist(); return;
  }
  if (name === 'canvas-profile-update') {
    const profile = store().panelLayoutProfiles.find(candidate => candidate.id === element.dataset.id);
    if (!profile) return;
    const layout = normalizeCanvasLayout(canvasCurrentLayout());
    storage.mutate(candidate => {
      const target = candidate.panelLayoutProfiles.find(item => item.id === profile.id);
      if (target) target.configuration = structuredClone(layout);
    });
    canvasLibraryError = ''; render(); await persist(); toast(`${t('已更新布局方案','Layout updated')} · ${profile.name}`); return;
  }
  if (name === 'canvas-profile-apply') {
    const profile = store().panelLayoutProfiles.find(candidate => candidate.id === element.dataset.id);
    if (profile) await loadCanvasLayout(profile.configuration);
    return;
  }
  if (name === 'canvas-profile-delete') {
    const profile = store().panelLayoutProfiles.find(candidate => candidate.id === element.dataset.id);
    if (!profile) return;
    await confirmAction(t('删除布局方案？'), `${t('将删除「','Delete "')}${profile.name}${t('」。画布当前排列不会改变。','". The current canvas arrangement will not change.')}`, async () => {
      storage.mutate(candidate => { candidate.panelLayoutProfiles = deleteCanvasProfile(candidate.panelLayoutProfiles, profile.id); });
      canvasLibraryError = ''; canvasRenamingId = null; render(); await persist(); toast(`${t('已删除布局方案','Layout deleted')} · ${profile.name}`);
    });
    return;
  }
  if (name === 'layout-move') {
    const id = element.dataset.id as WidgetId, delta = Number(element.dataset.delta);
    if (delta) await setPreference('enabledWidgets', moveWidget(store().settings.enabledWidgets, id, delta));
    return;
  }
  if (name === 'layout-toggle') {
    await setPreference('enabledWidgets', toggleWidget(store().settings.enabledWidgets, element.dataset.id as WidgetId));
    return;
  }
  if (name === 'layout-preset') { await setPreference('enabledWidgets', presetWidgets(element.dataset.id || '')); return; }
  if (name === 'layout-reset') { await setPreference('enabledWidgets', presetWidgets('balanced')); return; }
  if (name === 'layout-save') {
    const row = document.querySelector<HTMLElement>('[data-layout-save-row]');
    if (row) { row.hidden = false; const input = row.querySelector<HTMLInputElement>('input'); input?.focus(); input?.select(); }
    return;
  }
  if (name === 'layout-save-cancel') { closeLayoutSaveRow(); return; }
  if (name === 'layout-save-confirm') {
    const input = document.querySelector<HTMLInputElement>('#layout-name');
    if (!input) return;
    const layouts = saveLayout(store().settings.savedLayouts || [], input.value, store().settings.enabledWidgets, `layout-${Date.now().toString(36)}`);
    await setPreference('savedLayouts', layouts);
    closeLayoutSaveRow();
    toast(t('布局方案已保存','Layout saved'));
    return;
  }
  if (name === 'layout-apply-saved') {
    const layout = (store().settings.savedLayouts || []).find(item => item.id === element.dataset.id);
    if (layout) await setPreference('enabledWidgets', layout.widgets);
    return;
  }
  if (name === 'layout-delete-saved') {
    const layout = (store().settings.savedLayouts || []).find(item => item.id === element.dataset.id);
    if (layout) {
      await setPreference('savedLayouts', deleteLayout(store().settings.savedLayouts || [], layout.id));
      toast(`${t('已删除布局方案','Layout deleted')} · ${layout.name}`);
    }
    return;
  }
  if (name === 'shortcut-record') { beginShortcutRecording(); return; }
  if (name === 'claude-copy-config') {
    const status = await bridge.claudeStatus();
    if (!status.hookConfig) throw new Error(t('Claude Hook 尚未生成，请先开启接收','The Claude hook is not ready. Enable the receiver first.'));
    await copyText(status.hookConfig);
    toast(t('Claude Code Hook 配置已复制','Claude Code hook config copied'));
    return;
  }
  if (name === 'diagnostics-copy') {
    const settings = store().settings;
    const diagnostics = {
      product: 'XNook Windows', version: updateStatus?.currentVersion || '0.4.3', userAgent: navigator.userAgent,
      viewport: `${innerWidth}x${innerHeight}@${devicePixelRatio}`, appearance: settings.appearance, language: settings.language,
      panel: `${settings.panelWidth}x${settings.panelHeight}`, island: `${settings.islandWidth}x${settings.islandHeight}`,
      widgets: settings.enabledWidgets, savedLayouts: settings.savedLayouts?.length || 0, globalShortcut: settings.globalShortcut,
      captions: { enabled: settings.showLiveCaptions, language: settings.captionLanguage, state: captionStatus.state, locale: captionStatus.locale, lastError: captionStatus.lastError },
      hotkey: await bridge.hotkeyStatus(), hotkeyListener: { ready: hotkeyListenerReady, events: hotkeyEventCount, error: hotkeyListenerError }, storageBlocked: storage.blocked, native,
    };
    await copyText(JSON.stringify(diagnostics, null, 2));
    toast(t('诊断信息已复制','Diagnostics copied'));
    return;
  }
  if (name === 'shortcut-clear') { endShortcutRecording(); await setPreference('globalShortcut', null); return; }
  if (name === 'updates-install') {
    const path = await bridge.downloadUpdate();
    const go = window.confirm(`${t('已下载并校验更新安装包：','Verified update installer: ')}${path}\n\n${t('现在运行安装程序？','Run the installer now?')}`);
    if (go) await bridge.installUpdate(path);
    return;
  }
  if (name === 'updates-open') { await bridge.openUpdate(); return; }
  if (name === 'calendar-default') { await bridge.openCalendar(); return; }
  if (name === 'calendar-open') { const source = store().calendars.find(c => c.id === element.dataset.id); if (source) await bridge.openCalendar(source.path); return; }
  if (name === 'reminder-test') { await bridge.reminder(store().settings.reminderSound); return; }
  if (name === 'media-open') {
    if (!media.available || element.dataset.sourceId !== media.sourceId || element.dataset.sessionToken !== media.sessionToken || !media.sessionToken) throw new Error(t('播放器会话已变化，请重试','The player session changed. Try again.'));
    await bridge.openPlayer(element.dataset.sourceId!, element.dataset.sessionToken!); return;
  }
  if (name === 'file-copy') { const file = store().files.find(f => f.id === element.dataset.id); if (file) { await bridge.copyFiles([file.path]); toast(t('文件已复制到剪贴板','File copied to clipboard')); } return; }
  if (name === 'file-drag') return;
  if (name === 'exit-continue') { await cancelExit(); return; }
  if (name === 'exit-retry') { await bridge.cancelExit(); await beginExit(); return; }
  if (name === 'exit-discard-confirm') { await bridge.cancelExit(); await beginExit(true); return; }
  if (name === 'exit-discard') {
    const dialog = document.querySelector<HTMLDialogElement>('#exit-dialog');
    if (dialog) dialog.innerHTML = html`<h2>确认放弃未保存的修改？</h2><p>这次未能保存的内容会丢失，磁盘中已保存的原件不会被删除。</p><div>${button('exit-continue', t('继续编辑'), '', 'subtle')}${button('exit-discard-confirm', t('确认不保存并退出'), '', 'subtle danger')}</div>`;
    return;
  }
  if (name.startsWith('view:')) { await selectView(name.slice(5) as View); return; }
  if (name === 'expand' || name === 'collapse') { await transitionPanel(name === 'expand'); return; }
  if (name === 'switch') { await switchIsland(); return; }
  if (name === 'retry-save') { await persist(); return; }
  if (name === 'media-auto') { await selectMediaSource(null); return; }
  if (name.startsWith('media:')) { if (await mediaSelection.control(element.dataset.sourceId || '', element.dataset.sessionToken || '', name.slice(6) as MediaAction)) await pollMedia(); return; }
  if (name.startsWith('month:')) { month.setMonth(month.getMonth() + Number(name.slice(6))); void refreshCalendarView(); render(); return; }
  if (name.startsWith('day:')) { selectedDay = name.slice(4); render(); return; }
  if (name === 'calendar-today') { month = new Date(new Date().getFullYear(), new Date().getMonth(), 1); selectedDay = dayKey(new Date()); void refreshCalendarView(); render(); return; }
  if (name === 'note-select') { selectedNote = element.dataset.id!; render(); return; }
  if (name.startsWith('note-export-')) { const n = currentNote(); if (n) await nativePicker(() => bridge.export(noteTitle(n), n.content, name.endsWith('md') ? 'md' : 'txt')); return; }
  if (name === 'file-open' || name === 'file-reveal') { const f = store().files.find(f => f.id === element.dataset.id); if (f) await (name === 'file-open' ? bridge.open(f.path) : bridge.reveal(f.path)); return; }
  if (name === 'flow-file-open') { const f = sessionById(element.dataset.session)?.linkedFiles[Number(element.dataset.index)]; if (f) await bridge.open(f.path); return; }
  if (name === 'flow-note-open') { const s = sessionById(element.dataset.id); if (s) await openSessionNote(s); return; }
  if (storage.blocked) throw new Error(t('原始数据受到保护，修复后才能编辑'));
  if (name === 'flow-history-delete') {
    const id = element.dataset.id, session = store().history.find(item => item.id === id); if (!session) return;
    await confirmAction(t('删除任务记录？','Delete task record?'), t(`将删除「${session.title}」的任务记录和快照。源笔记和磁盘文件会保留。`, `Delete the record and snapshots for “${session.title}”? Source notes and files will remain.`), async () => {
      storage.mutate(candidate => { candidate.history = candidate.history.filter(item => item.id !== id); }, true);
      if (selectedHistory === id) selectedHistory = null;
      render(); await persist();
    }); return;
  }
  if (name === 'license-activate') {
    if (!native) throw new Error(t('授权只能在 Windows 客户端激活','Licenses can only be activated in the Windows client'));
    const input = document.querySelector<HTMLInputElement>('#license-code');
    const code = input?.value.trim() || '';
    if (!code) throw new Error(t('请输入激活码','Enter an activation code'));
    const next = await bridge.activateLicense(code);
    applyLicenseStatus(next);
    toast(next.state === 'licensed' || next.state === 'trial' ? t('授权已激活','License activated') : next.message);
    render();
    return;
  }
  if (name === 'license-connect') {
    if (!native) throw new Error(t('授权只能在 Windows 客户端连接','Licensing is available in the Windows client'));
    applyLicenseStatus(await bridge.licenseConnect());
    render();
    return;
  }
  if (name === 'license-deactivate') {
    if (!native) throw new Error(t('授权只能在 Windows 客户端解绑','Licensing is available in the Windows client'));
    if (!window.confirm(t('解绑后这台电脑会立即失去离线授权，需重新激活。继续？','This PC will lose its offline license immediately and must be activated again. Continue?'))) return;
    const next = await bridge.licenseDeactivate();
    applyLicenseStatus(next);
    toast(t('本机授权已解绑','This PC has been deactivated'));
    render();
    return;
  }
  if (name === 'gif-import') {
    nativeDialog = true;
    try { const gif = await bridge.importGif(); ensureEditing(); if (gif) { await setPreference('selectedGifId', gif.id); await refreshGifs(); if (view === 'settings') render(); } }
    finally { nativeDialog = false; } return;
  }
  if (name === 'gif-delete') {
    const id = store().settings.selectedGifId; if (!id) return;
    await confirmAction(t('删除所选 GIF？','Delete selected GIF?'), t('只删除 XNook 保存的副本，不删除导入来源。','Only the XNook copy is removed; the original remains.'), async () => {
      await bridge.deleteGif(id); await setPreference('selectedGifId', null); await refreshGifs(); if (view === 'settings') render();
    }); return;
  }
  if (name === 'calendar-url-subscribe') {
    if (!native) throw new Error(t('日历订阅需要 Windows 客户端','Calendar subscriptions require the Windows client'));
    const input = document.querySelector<HTMLInputElement>('#calendar-url');
    const url = input?.value.trim() || '';
    if (!/^https:\/\/.+/i.test(url)) throw new Error(t('请输入完整的 HTTPS 日历订阅地址','Enter a complete HTTPS calendar feed URL'));
    const file = await bridge.refreshCalendar(url);
    await importCalendar(file);
    return;
  }
  if (name === 'calendar-import') {
    if (native) { const file = await nativePicker(bridge.calendar); if (file) await importCalendar(file); }
    else document.querySelector<HTMLInputElement>('#ics-input')?.click();
    return;
  }
  if (name === 'calendar-refresh') {
    const c = store().calendars.find(c => c.id === element.dataset.id), currentStore = store(), before = calendarSnapshot();
    if (c) { const file = await bridge.refreshCalendar(c.path); if (store() === currentStore && calendarSourcesCurrent(before)) await importCalendar(file); }
    return;
  }
  if (name === 'calendar-remove') { storage.mutate(candidate => { candidate.calendars = candidate.calendars.filter(c => c.id !== element.dataset.id); }, true); refreshEvents(); }
  else if (name === 'note-new') { const n = newNote(); storage.mutate(candidate => { candidate.notes.push(n); }); selectedNote = n.id; view = 'notes'; search = ''; }
  else if (name === 'note-delete') { deleted = storage.mutate(candidate => deleteNote(candidate, selectedNote!), true); selectedNote = searchNotes(store().notes, search)[0]?.id || null; }
  else if (name === 'note-undo') { if (deleted) { storage.mutate(candidate => undoDeleteNote(candidate, deleted!)); selectedNote = deleted.id; deleted = null; } }
  else if (name === 'note-link') { const n = currentNote(); if (n) { storage.mutate(candidate => linkNote(candidate, n)); toast(t('已关联到当前任务')); } }
  else if (name === 'files-add') { const files = await nativePicker(bridge.files); if (!files) return; ensureEditing(); storage.mutate(candidate => addFiles(candidate, files)); }
  else if (name === 'file-remove') storage.mutate(candidate => { candidate.files = candidate.files.filter(f => f.id !== element.dataset.id); }, true);
  else if (name === 'event-flow') { const e = events.find(e => e.id === element.dataset.id); if (e) { storage.mutate(candidate => startSession(candidate, e.title, e.id, e.end)); allHistory=false; selectedHistory=null; view = 'flow'; } }
  else if (name === 'flow-end') storage.mutate(candidate => endSession(candidate));
  else if (name === 'flow-resume') { storage.mutate(candidate => resumeSession(candidate, element.dataset.id!)); allHistory=false; selectedHistory=null; }
  else if (name === 'flow-files') { storage.mutate(candidate => linkFiles(candidate)); toast(t('文件架已关联到当前任务')); }
  else if (name === 'flow-note') {
    const active = store().activeSession!;
    if (active.linkedNote) { await openSessionNote(active); return; }
    const n = newNote(active.title); storage.mutate(candidate => { candidate.notes.push(n); linkNote(candidate, n); }); selectedNote = n.id; view = 'notes';
  } else return;
  render(); await persist();
  if (name==='files-add' || name==='file-remove') void refreshFileStatuses();
  if (name === 'note-new' || name === 'flow-note') document.querySelector<HTMLInputElement>('#note-title')?.focus();
}
root.addEventListener('click', event => {
  if (pillGesture.consumeClick()) { event.preventDefault(); event.stopPropagation(); return; }
  panelActionAt = Date.now(); collapsePolicy.reset();
  const target = (event.target as HTMLElement).closest<HTMLElement>('[data-action]');
  closeContextMenu(!target);
  if (target) void perform(() => action(target.dataset.action!, target));
});
function closeContextMenu(resize = true): void {
  if (!contextMenuOpen) return;
  contextMenuOpen=false; document.querySelector('#pill-menu')?.remove();
  if (resize) void perform(resizeWindow);
}
root.addEventListener('contextmenu',event=>{
  if (expanded || !(event.target as HTMLElement).closest('.pill,.pill-ticker')) return;
  event.preventDefault();
  void perform(async()=>{
    closeContextMenu(false); contextMenuOpen=true; await resizeWindow(); await bridge.focus();
    if (!contextMenuOpen || expanded) return;
    const menu=document.createElement('div'); menu.id='pill-menu'; menu.setAttribute('role','menu'); menu.setAttribute('aria-label',t('XNook 菜单','XNook menu'));
    menu.style.top=`${windowSize(store().settings,false,tickerVisible()).height}px`;
    menu.innerHTML=button('view:settings',t('设置'),'settings','text-button','role="menuitem"')+button('safe-exit',t('退出 XNook','Quit XNook'),'close','text-button','role="menuitem"');
    root.append(menu); menu.querySelector<HTMLButtonElement>('button')?.focus();
  });
});
document.addEventListener('keydown',event=>{ if (contextMenuOpen && event.key==='Escape') { event.preventDefault(); closeContextMenu(); } },true);
window.addEventListener('blur',()=>closeContextMenu());
let pillDragQueue=Promise.resolve(), pillUpdateQueued=false;
function applyPillGesture(action: ReturnType<PillGesture['move']> | ReturnType<PillGesture['end']>): void {
  if (action==='expand') { void perform(()=>transitionPanel(true)); return; }
  if (action==='none') return;
  if (action==='dragUpdate' && pillUpdateQueued) return;
  if (action==='dragUpdate') pillUpdateQueued=true;
  const phase=action==='dragBegin' ? 'begin' : action==='dragEnd' ? 'end' : 'update';
  const next=pillDragQueue.then(()=>bridge.drag(phase));
  pillDragQueue=next.then(()=>{},error=>{ toast(String(error)); }).finally(()=>{ if(action==='dragUpdate') pillUpdateQueued=false; });
}
root.addEventListener('pointerdown',event=>{
  const target=event.target as HTMLElement;
  const eligible=!expanded && event.button===0 && !!target.closest('.pill-open,.pill-copy,.pill-ticker') && !target.closest('.pill-art,.pill-switch') && !contextMenuOpen;
  if (pillGesture.begin(event.pointerId,event.clientX,event.clientY,eligible)) (event.target as Element).setPointerCapture(event.pointerId);
});
root.addEventListener('pointermove',event=>{
  const action=pillGesture.move(event.pointerId,event.clientX,event.clientY);
  if (action!=='none') event.preventDefault();
  applyPillGesture(action);
});
root.addEventListener('pointerup',event=>{
  applyPillGesture(pillGesture.end(event.pointerId));
  if ((event.target as Element).hasPointerCapture(event.pointerId)) (event.target as Element).releasePointerCapture(event.pointerId);
});
root.addEventListener('pointercancel',event=>applyPillGesture(pillGesture.cancel(event.pointerId)));
root.addEventListener('lostpointercapture',event=>applyPillGesture(pillGesture.cancel(event.pointerId)));
root.addEventListener('submit', event => {
  if ((event.target as HTMLElement).id !== 'flow-start-form') return;
  event.preventDefault();
  void perform(async () => { ensureEditing(); if (storage.blocked) throw new Error(t('存储受保护')); const title = document.querySelector<HTMLInputElement>('#flow-title')!.value; storage.mutate(candidate => startSession(candidate, title.trim() || t('未命名任务','Untitled task'))); flowDraft = ''; render(); await persist(); });
});
root.addEventListener('compositionstart', () => { composing = true; });
root.addEventListener('compositionend', event => { composing = false; updateEditor(event.target as HTMLInputElement); });
function updateEditor(target: HTMLInputElement | HTMLTextAreaElement): void {
  if (storage.blocked || exitGate.pending) return;
  if (target.id === 'flow-title') { flowDraft = target.value; return; }
  if (target.id === 'note-search') {
    search = target.value;
    const list = document.querySelector('#note-list'); if (list) list.innerHTML = renderNoteList(searchNotes(store().notes, search));
    return;
  }
  const note = currentNote();
  if (!note || !['note-title', 'note-content'].includes(target.id)) return;
  if (target.id === 'note-title') note.title = target.value; else note.content = target.value;
  note.updatedAt = new Date().toISOString(); refreshLinkedNote(store(), note);
  if (composing) return;
  scheduleSave();
  const length = document.querySelector('#note-length'); if (length) length.textContent = `${note.content.length}${t(' 字', ' characters')}`;
  const list = document.querySelector('#note-list'); if (list) list.innerHTML = renderNoteList(searchNotes(store().notes, search));
}
root.addEventListener('input', event => {
  panelActionAt = Date.now(); collapsePolicy.reset(); updateEditor(event.target as HTMLInputElement);
  const target = event.target as HTMLInputElement;
  if (target.id !== 'settings-search') return;
  const query = target.value.trim().toLocaleLowerCase();
  let hits = 0;
  for (const section of root.querySelectorAll<HTMLElement>('.preference-section')) {
    const match = !query || (section.textContent || '').toLocaleLowerCase().includes(query);
    section.hidden = !match;
    if (match && query) section.setAttribute('open', '');
    if (match) hits++;
  }
  const empty = root.querySelector<HTMLElement>('[data-settings-empty]');
  if (empty) empty.hidden = !query || hits > 0;
});
root.addEventListener('keydown', event => {
  const target = event.target as HTMLElement;
  if (target.id === 'layout-name' && event.key === 'Enter') { event.preventDefault(); void perform(() => action('layout-save-confirm', target)); }
  if (target.id === 'layout-name' && event.key === 'Escape') { event.preventDefault(); closeLayoutSaveRow(); }
});
root.addEventListener('pointerenter', () => {
  pointerInside = true; hoverEnteredAt = Date.now(); collapsePolicy.reset();
  if (!expanded && !reduceMotion() && store().settings.jellyIntensity !== 'off') { root.classList.remove('jelly'); requestAnimationFrame(() => root.classList.add('jelly')); }
});
root.addEventListener('pointerleave', () => { pointerInside = false; root.style.setProperty('--magnetic-x','0px'); root.classList.remove('jelly'); });
root.addEventListener('pointermove', event => {
  if (expanded || reduceMotion() || !store().settings.magnetic) return;
  const rect = root.getBoundingClientRect(), island = root.querySelector<HTMLElement>('.island');
  if (!island) return;
  const width = Number.parseFloat(getComputedStyle(island).width);
  root.style.setProperty('--magnetic-x', `${magneticOffset(event.clientX - rect.left - rect.width / 2, rect.width, width)}px`);
});
root.addEventListener('pointerdown', event => {
  const target = (event.target as HTMLElement).closest<HTMLElement>('[data-drag-file]');
  if (!target || event.button !== 0 || exitGate.pending) return;
  event.preventDefault();
  const file = store().files.find(file => file.id === target.dataset.dragFile); if (!file) return;
  fileDragging = true;
  void perform(async () => { try { await bridge.dragFiles([file.path]); } finally { fileDragging = false; panelActionAt = Date.now(); } });
});
root.addEventListener('change', event => {
  const target = event.target as HTMLInputElement;
  void perform(async () => {
    ensureEditing();
    panelActionAt = Date.now();
    if (target.id === 'canvas-module' && canvasEditing) {
      canvasSelected = target.value as CanvasModuleId; render(); return;
    }
    if (target.id === 'canvas-width' && canvasEditing && canvasDraft) {
      const item = canvasSelectedItem(canvasDraft); if (!item) return;
      canvasDraft = resizeCanvasModule(canvasDraft, item.id, Number(target.value), item.rows); canvasSelected = item.id; render(); return;
    }
    if (target.id === 'canvas-height' && canvasEditing && canvasDraft) {
      const item = canvasSelectedItem(canvasDraft); if (!item) return;
      canvasDraft = resizeCanvasModule(canvasDraft, item.id, item.columns, Number(target.value)); canvasSelected = item.id; render(); return;
    }
    if (target.id === 'canvas-visible' && canvasEditing && canvasDraft) {
      canvasDraft = setCanvasModuleVisible(canvasDraft, canvasSelected, target.checked); render(); return;
    }
    if (target.dataset.pref) { await setPreference(target.dataset.pref as keyof Settings, target.type === 'checkbox' ? target.checked : target.type === 'number' ? Number(target.value) : target.dataset.pref === 'selectedGifId' ? target.value || null : target.value); return; }
    if (target.dataset.shared) {
      if (!sharedReady) throw new Error(t('联动配置尚未读取','Shared preferences have not loaded'));
      const key = target.dataset.shared as keyof IslandPreferences, value = target.type === 'checkbox' ? target.checked : target.value;
      sharedRevision++; sharedPending++; updateSharedControls();
      const attempt = sharedPreferenceQueue.then(async () => {
        try { sharedPreferences = await bridge.setIslandPreferences({ ...sharedPreferences, [key]: value }); }
        finally { sharedPending--; updateSharedControls(); }
      });
      sharedPreferenceQueue = attempt.catch(() => {});
      try { await attempt; } catch (error) { await refreshSharedPreferences(); throw error; }
      return;
    }
    if (target.id === 'ics-input' && target.files?.[0]) {
      const file = target.files[0]; if (file.size > 5 * 1024 * 1024) throw new Error(t('日历文件超过 5 MiB'));
      await importCalendar({ name: file.name, path: `browser-preview:${file.name}`, content: await file.text() });
    }
    if (target.id === 'media-source-select') await selectMediaSource(target.value || null);
    if (target.id === 'compact-nav' && [...visibleWidgets(),view].includes(target.value as View)) await selectView(target.value as View);
    if (target.id === 'media-seek') { if (await mediaSelection.control(target.dataset.sourceId || '', target.dataset.sessionToken || '', 'seek', Number(target.value))) await pollMedia(); }
  });
});
root.addEventListener('focusin', event => {
  if ((event.target as HTMLElement).matches('input, textarea, select, [contenteditable]')) void perform(bridge.focus);
});
root.addEventListener('focusout', event => {
  const id = (event.target as HTMLElement).id;
  if (id === 'media-source-select' || id === 'media-seek') setTimeout(() => {
    if (mediaSelectorDirty) updateSourcePicker();
    if (mediaContentDirty) updateMediaPanel();
  }, 0);
});
function beginCanvasPointer(event: PointerEvent, id: CanvasModuleId, resizing: boolean): void {
  if (!canvasEditing || !canvasDraft || event.button !== 0) return;
  const item = canvasDraft.items.find(candidate => candidate.id === id);
  const card = (event.target as HTMLElement).closest<HTMLElement>('.canvas-module');
  const grid = card?.closest<HTMLElement>('.canvas-grid');
  if (!item || !card || !grid) return;
  event.preventDefault();
  const computed = getComputedStyle(grid);
  const columnGap = Number.parseFloat(computed.columnGap) || 8;
  const rowGap = Number.parseFloat(computed.rowGap) || columnGap;
  const rowHeight = Number.parseFloat(computed.gridAutoRows) || 58;
  const cellWidth = Math.max(1, (grid.clientWidth - columnGap * 11) / 12);
  const handle = event.target as HTMLElement;
  const startX = event.clientX, startY = event.clientY;
  const startColumn = item.column, startRow = item.row, startColumns = item.columns, startRows = item.rows;
  let column = startColumn, row = startRow, columns = startColumns, rows = startRows, moved = false;
  handle.setPointerCapture(event.pointerId);
  const move = (moveEvent: PointerEvent): void => {
    const deltaX = moveEvent.clientX - startX, deltaY = moveEvent.clientY - startY;
    if (!resizing) {
      column = Math.min(Math.max(startColumn + Math.round(deltaX / (cellWidth + columnGap)), 0), 12 - startColumns);
      row = Math.min(Math.max(startRow + Math.round(deltaY / (rowHeight + rowGap)), 0), 64 - startRows);
      card.style.gridColumn = `${column + 1} / span ${startColumns}`;
      card.style.gridRow = `${row + 1} / span ${startRows}`;
      moved = moved || column !== startColumn || row !== startRow;
    } else {
      const targetColumns = (startColumns * cellWidth + (startColumns - 1) * columnGap + deltaX + columnGap) / (cellWidth + columnGap);
      const targetRows = (startRows * rowHeight + (startRows - 1) * rowGap + deltaY + rowGap) / (rowHeight + rowGap);
      const availableColumns = [...canvasAllowedColumns];
      const minimumRows = canvasMinimumRows[id];
      columns = availableColumns.reduce((best, value) => Math.abs(value - targetColumns) < Math.abs(best - targetColumns) ? value : best, availableColumns[0]);
      columns = Math.min(columns, 12 - startColumn);
      rows = canvasAllowedRows.filter(value => value >= minimumRows).reduce((best, value) => Math.abs(value - targetRows) < Math.abs(best - targetRows) ? value : best, minimumRows);
      rows = Math.min(rows, 64 - startRow);
      card.style.gridColumn = `${startColumn + 1} / span ${columns}`;
      card.style.gridRow = `${startRow + 1} / span ${rows}`;
      moved = moved || columns !== startColumns || rows !== startRows;
    }
    moveEvent.preventDefault();
  };
  const end = (): void => {
    handle.removeEventListener('pointermove', move);
    handle.removeEventListener('pointerup', end);
    handle.removeEventListener('pointercancel', end);
    if (handle.hasPointerCapture(event.pointerId)) handle.releasePointerCapture(event.pointerId);
    if (!moved || !canvasDraft) return;
    canvasDraft = resizing ? resizeCanvasModule(canvasDraft, id, columns, rows) : moveCanvasModule(canvasDraft, id, column, row);
    canvasSelected = id; render();
  };
  handle.addEventListener('pointermove', move);
  handle.addEventListener('pointerup', end);
  handle.addEventListener('pointercancel', end);
}
root.addEventListener('pointerdown', event => {
  if (!canvasEditing) return;
  const drag = (event.target as HTMLElement).closest<HTMLElement>('[data-canvas-drag]');
  if (drag?.dataset.canvasDrag) { event.stopPropagation(); beginCanvasPointer(event, drag.dataset.canvasDrag as CanvasModuleId, false); return; }
  const resize = (event.target as HTMLElement).closest<HTMLElement>('[data-canvas-resize]');
  if (resize?.dataset.canvasResize) { event.stopPropagation(); beginCanvasPointer(event, resize.dataset.canvasResize as CanvasModuleId, true); return; }
}, true);
root.addEventListener('pointerdown', event => { panelActionAt = Date.now(); collapsePolicy.reset(); if ((event.target as HTMLElement).id === 'media-seek') seeking = true; });
root.addEventListener('pointerup', () => { seeking = false; });
root.addEventListener('pointercancel', () => { seeking = false; });
let wheelDistance = 0, wheelAt = 0, wheelCooldown = 0;
root.addEventListener('wheel', event => {
  const target = event.target as HTMLElement;
  if (protectedInteraction() || target.closest('input, textarea, select, [contenteditable], .note-editor')) return;
  const now = Date.now(); if (now < wheelCooldown) return;
  if (Math.abs(event.deltaY) > Math.abs(event.deltaX) && store().settings.scrollExpand) {
    if (!expanded && event.deltaY > 6) { event.preventDefault(); wheelCooldown = now + 700; void perform(() => transitionPanel(true)); }
    else if (expanded && event.deltaY < -12) {
      let scrolled = false; for (let node: HTMLElement | null = target; node && node !== root; node = node.parentElement) if (node.scrollTop > 1) scrolled = true;
      if (!scrolled) { event.preventDefault(); wheelCooldown = now + 700; void perform(() => transitionPanel(false)); }
    }
    return;
  }
  if (expanded || !sharedReady || !sharedPreferences.swipeEnabled || Math.abs(event.deltaX) <= Math.abs(event.deltaY) || Math.abs(event.deltaX) < 2) return;
  if (now - wheelAt > 250) wheelDistance = 0;
  wheelAt = now; wheelDistance += event.deltaX;
  if (Math.abs(wheelDistance) > {low:120,medium:80,high:45}[sharedPreferences.sensitivity]) { event.preventDefault(); wheelCooldown = now + 1800; wheelDistance = 0; void perform(switchIsland); }
}, { passive: false });
document.addEventListener('keydown', event => {
  if (exitGate.pending) return;
  panelActionAt = Date.now(); collapsePolicy.reset();
  if ((event.target as HTMLElement).closest('dialog')) return;
  const shortcut = panelShortcut({ ...event, key: event.key, ctrlKey: event.ctrlKey, metaKey: event.metaKey,
    altKey: event.altKey, shiftKey: event.shiftKey, repeat: event.repeat, isComposing: event.isComposing || composing }, expanded);
  if (!shortcut) return;
  event.preventDefault();
  const homeView: View = store().settings.canvasPrimary ? 'canvas' : 'overview';
  if (shortcut === 'escape') void perform(() => { if (view==='flow' && selectedHistory) { selectedHistory=null; render(); } else if (view==='flow' && allHistory) { allHistory=false; render(); } else return view === homeView ? action('collapse', root) : selectView(homeView); });
  else if (shortcut === 'save') { if (!storage.blocked) void perform(persist); }
  else if (shortcut === 'new-note') void perform(() => action('note-new', root));
  else if (shortcut === 'overview') void perform(() => selectView(homeView));
  else if (visibleWidgets().includes(shortcut)) void perform(() => selectView(shortcut));
});
document.addEventListener('keydown', event => {
  if (!recordingShortcut) return;
  event.preventDefault(); event.stopImmediatePropagation();
  if (event.key === 'Escape') { endShortcutRecording(t('已取消录制','Recording cancelled')); render(); return; }
  if (['Control','Alt','Shift','Meta','OS','Win'].includes(event.key)) return;
  const key = shortcutKeyLabel(event.key);
  if (!key) { toast(t('快捷键主键仅支持字母、数字、F1–F24 或空格','Shortcut keys support letters, numbers, F1–F24 or Space')); return; }
  const parts: string[] = [];
  if (event.ctrlKey) parts.push('Ctrl'); if (event.altKey) parts.push('Alt');
  if (event.shiftKey) parts.push('Shift'); if (event.metaKey) parts.push('Win');
  if (!event.ctrlKey && !event.altKey && !event.metaKey) { toast(t('快捷键必须包含 Ctrl、Alt 或 Win','Shortcut must include Ctrl, Alt or Win')); return; }
  const accelerator = [...parts, key].join('+');
  endShortcutRecording();
  void perform(async () => { try { await setPreference('globalShortcut', accelerator); toast(`${t('全局快捷键已设为','Global shortcut set to')} ${accelerator}`); } catch (error) { render(); throw error; } });
}, true);
let dragging = false, dragPending = false;
root.addEventListener('pointerdown', event => { if ((event.target as HTMLElement).id === 'drag-handle' && event.button === 0) { dragging = true; (event.target as HTMLElement).setPointerCapture(event.pointerId); void perform(() => bridge.drag('begin')); } });
root.addEventListener('pointermove', () => { if (dragging && !dragPending) { dragPending = true; void bridge.drag('update').catch(error => toast(String(error))).finally(() => { dragPending = false; }); } });
function endDrag(): void { if (dragging) { dragging = false; void perform(() => bridge.drag('end')); } }
root.addEventListener('pointerup', endDrag); root.addEventListener('pointercancel', endDrag);
// 布局编辑器：拖动左侧手柄排序，松手后把可见组件顺序持久化。
let layoutDrag: { id: WidgetId; pointerId: number } | null = null;
const layoutRow = (id: string): HTMLElement | null => root.querySelector<HTMLElement>(`[data-widget-row="${id}"]`);
root.addEventListener('pointerdown', event => {
  const grip = (event.target as HTMLElement).closest<HTMLElement>('.layout-grip');
  const row = grip?.closest<HTMLElement>('[data-widget-row]');
  const id = row?.dataset.widgetRow as WidgetId | undefined;
  if (!grip || !row || !id || grip.dataset.disabled === 'true' || event.button !== 0) return;
  layoutDrag = { id, pointerId: event.pointerId };
  grip.setPointerCapture(event.pointerId); row.classList.add('dragging'); event.preventDefault();
});
root.addEventListener('pointermove', event => {
  if (!layoutDrag || event.pointerId !== layoutDrag.pointerId) return;
  const target = document.elementFromPoint(event.clientX, event.clientY)?.closest<HTMLElement>('[data-widget-row]');
  const dragged = layoutRow(layoutDrag.id);
  if (!target || !dragged || !target.parentElement || target.dataset.widgetRow === layoutDrag.id) return;
  const rect = target.getBoundingClientRect();
  target.parentElement.insertBefore(dragged, event.clientY < rect.top + rect.height / 2 ? target : target.nextSibling);
});
function endLayoutDrag(event: PointerEvent): void {
  if (!layoutDrag || event.pointerId !== layoutDrag.pointerId) return;
  const dragged = layoutRow(layoutDrag.id); layoutDrag = null; dragged?.classList.remove('dragging');
  const order = [...root.querySelectorAll<HTMLElement>('[data-widget-row]')]
    .map(row => row.dataset.widgetRow)
    .filter((id): id is WidgetId => store().settings.enabledWidgets.includes(id as WidgetId));
  if (order.join('|') !== store().settings.enabledWidgets.join('|')) void perform(() => setPreference('enabledWidgets', order));
}
root.addEventListener('pointerup', endLayoutDrag); root.addEventListener('pointercancel', endLayoutDrag);
async function selectMediaSource(preferredSourceId: string | null): Promise<void> {
  ensureEditing();
  if (storage.blocked) throw new Error(t('存储受保护，暂时不能保存播放器选择'));
  const attempt = preferenceQueue.then(async () => {
    storage.mutate(candidate => { candidate.settings.preferredMediaSourceId = preferredSourceId; });
    mediaSelection.select(preferredSourceId);
    media = mediaSelection.snapshot;
    mediaKey = ''; lyricController.cancel(); lyrics = null; lyricStatus = '';
    updateMediaPanel(true); updateMediaOverview();
    const saving = persist();
    void pollMedia();
    await saving;
  });
  preferenceQueue = attempt.catch(() => {});
  await attempt;
}
async function pollMedia(): Promise<void> {
    if (licenseBlocked) return;
    const previous = media, previousTicker=tickerVisible(), next = await mediaSelection.poll();
    if (!next) return;
    media = next;
    const generation = mediaSelection.generation;
    const nextKey = next.available ? trackKey(next) : '';
    const trackChanged = nextKey !== mediaKey;
    const sessionChanged = previous.sessionToken !== next.sessionToken;
    if (trackChanged || sessionChanged) {
      mediaKey = nextKey; lyricController.cancel(); lyrics = null; lyricStatus = '';
      if (next.available && store().settings.lyricsEnabled) {
        lyricStatus = t('正在寻找歌词…');
        const onError = (error: unknown): void => {
          if (mediaSelection.generation === generation && mediaKey === nextKey) { lyricStatus = `${t('歌词暂不可用：', 'Lyrics unavailable: ')}${String(error)}`; updateLyrics(); }
        };
        void lyricController.load(next, value => {
          if (mediaSelection.generation !== generation || mediaKey !== nextKey) return;
          lyrics = value; lyricStatus = value ? '' : t('没有找到可靠匹配的歌词'); updateLyrics();
        }, onError).catch(onError);
      }
    }
    updateSourcePicker();
    if (trackChanged || sessionChanged || previous.playing !== next.playing || previous.available !== next.available
      || previous.canSeek !== next.canSeek || previous.canPlayPause !== next.canPlayPause
      || previous.canNext !== next.canNext || previous.canPrevious !== next.canPrevious
      || (previous.position === null) !== (next.position === null) || previous.artwork !== next.artwork
      || previous.duration !== next.duration || previous.error !== next.error) updateMediaPanel(trackChanged || sessionChanged || previous.sourceId !== next.sourceId || (previous.available && !next.available));
    updateMediaOverview();
    if (previous.available !== next.available || previous.playing !== next.playing || previous.artwork !== next.artwork || sessionChanged) {
      updatePillDecorations();
      if (!expanded && previousTicker !== tickerVisible()) await resizeWindow();
    }
}
function ambientKey(): string {
  return [media.sessionToken || media.sourceId, media.title, media.artist, media.artwork?.length || 0].join('\u0000');
}
function paintMediaAmbient(palette: AmbientPalette | null): void {
  for (const surface of document.querySelectorAll<HTMLElement>('[data-media-ambient]')) {
    if (!palette || store().settings.mediaAmbientStyle === 'off') {
      surface.removeAttribute('data-ambient-ready');
      surface.style.removeProperty('--ambient-primary');
      surface.style.removeProperty('--ambient-secondary');
      continue;
    }
    const colors = paletteCss(palette);
    surface.dataset.ambientReady = 'true';
    surface.style.setProperty('--ambient-primary', colors.primary);
    surface.style.setProperty('--ambient-secondary', colors.secondary);
  }
}
/** 只在换歌时解码封面；同一首歌的每秒轮询不会重复取样。 */
async function refreshMediaAmbient(): Promise<void> {
  const generation = ++ambientGeneration;
  const style = store().settings.mediaAmbientStyle;
  if (style === 'off' || !media.available || !media.artwork || !/^data:image\//.test(media.artwork)) { paintMediaAmbient(null); return; }
  const key = ambientKey();
  const cached = ambientPaletteCache.get(key);
  if (cached) { paintMediaAmbient(cached); return; }
  const image = new Image();
  image.src = media.artwork;
  try { await image.decode(); } catch { return; }
  if (generation !== ambientGeneration) return;
  const palette = extractAmbientPalette(image);
  if (!palette) { paintMediaAmbient(null); return; }
  ambientPaletteCache.clear();
  ambientPaletteCache.set(key, palette);
  if (generation === ambientGeneration) paintMediaAmbient(palette);
}
function updateMediaOverview(): void {
  const track = document.querySelector('#overview-track'); if (track) track.textContent = media.available ? media.title : t('等待音乐响起');
  const artist = document.querySelector('#overview-artist'); if (artist) artist.textContent = media.available ? media.artist : t('连接 Windows 系统媒体会话');
  const pill = document.querySelector('#pill-detail'); if (pill) pill.textContent = store().activeSession?.title || (media.available ? media.title : t('留一点空间给自己'));
  root.dataset.playing=String(media.available && media.playing);
  const controls=document.querySelector<HTMLElement>('#overview-media-controls');
  if (controls) {
    const signature=JSON.stringify([media.sourceId,media.sessionToken,media.available,media.playing,media.canPrevious,media.canNext,media.canPlayPause]);
    if (controls.dataset.signature!==signature) {
      const focused=controls.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.action : null;
      controls.innerHTML=renderOverviewMediaControls(); controls.dataset.signature=signature;
      if (focused) [...controls.querySelectorAll<HTMLElement>('[data-action]')].find(button=>button.dataset.action===focused)?.focus({preventScroll:true});
    }
  }
  void refreshMediaAmbient();
}
function updateSourcePicker(): void {
  const select = document.querySelector<HTMLSelectElement>('#media-source-select');
  const status = document.querySelector('#media-source-status'); if (status) status.textContent = sourceStatus();
  if (!select) return;
  if (document.activeElement === select) { mediaSelectorDirty = true; return; }
  const signature = JSON.stringify([mediaSelection.preferredSourceId, media.playerName, media.sources]);
  if (select.dataset.signature !== signature) { select.innerHTML = renderSourceOptions(); select.dataset.signature = signature; }
  mediaSelectorDirty = false;
}
function updateLyrics(): void {
  const target = document.querySelector('#lyrics'); if (target) target.innerHTML = renderLyrics();
  updateClock();
}
function updateMediaPanel(force = false): void {
  updateSourcePicker();
  const panel = document.querySelector('#media-content');
  if (!panel) return;
  if (!force && (seeking || document.activeElement?.id === 'media-seek')) { mediaContentDirty = true; return; }
  panel.innerHTML = renderMediaContent(); mediaContentDirty = false; updateClock(); void refreshMediaAmbient();
}
const tickerLayouts = new WeakMap<HTMLElement, string>();
function updateClock(): void {
  if (document.hidden) return;
  const position = mediaPosition(media);
  const label = document.querySelector('#media-position'), formatted = formatTime(position); if (label && label.textContent !== formatted) label.textContent = formatted;
  const progress = document.querySelector<HTMLInputElement>('#media-seek'); if (progress && document.activeElement !== progress) progress.value = String(position || 0);
  const line = position === null ? -1 : currentLyric(lyrics?.lines || [], position);
  for (const element of document.querySelectorAll<HTMLElement>('[data-lyric]')) {
    const active = Number(element.dataset.lyric) === line;
    if (active && !element.classList.contains('current')) element.scrollIntoView({ behavior: reduceMotion() ? 'instant' : 'smooth', block: 'nearest' });
    element.classList.toggle('current', active);
  }
  for (const element of document.querySelectorAll<HTMLElement>('[data-elapsed]')) {
    if (store().activeSession) { const elapsed = formatTime(Math.max(0, (Date.now() - +new Date(store().activeSession!.startedAt)) / 1000)); if (element.textContent !== elapsed) element.textContent = elapsed; }
  }
  const ticker = document.querySelector<HTMLElement>('#pill-ticker-text');
  if (ticker) {
    const text = activeTicker();
    if (ticker.title !== text) ticker.title=text;
    if (ticker.textContent !== text) { ticker.textContent = text; ticker.style.animation = 'none'; requestAnimationFrame(() => { if (!document.hidden && ticker.isConnected) ticker.style.animation = ''; }); }
    const width = ticker.scrollWidth, viewport = ticker.parentElement?.clientWidth || 0, speed = store().settings.tickerSpeed;
    const layout = JSON.stringify([text, width, viewport, speed, reduceMotion()]);
    if (tickerLayouts.get(ticker) !== layout) {
      tickerLayouts.set(ticker, layout);
      const distance = Math.max(0, width - viewport);
      ticker.style.setProperty('--ticker-distance', `${distance}px`); ticker.style.setProperty('--ticker-duration', `${Math.max(1, distance / speed)}s`);
      ticker.classList.toggle('scrolling', distance > 1 && !reduceMotion());
    }
  }
}
function checkFocusDeadline(): void {
  if (!store().settings.activityNotificationsEnabled || storage.blocked) return;
  const session = store().activeSession;
  if (!session?.scheduledEndAt) return;
  const deadline = Date.parse(session.scheduledEndAt);
  if (!Number.isFinite(deadline) || Date.now() < deadline) return;
  const key = `${session.id}@${deadline}`;
  if (store().notifiedDeadlines.includes(key)) return;
  try {
    storage.mutate(candidate => {
      candidate.notifiedDeadlines = [...new Set([...candidate.notifiedDeadlines, key])].slice(-5000);
    });
  } catch { return; }
  scheduleSave();
  publishActivity(`${t('任务「','Task “')}${session.title}${t('」已到计划结束时间','” reached its planned end')}`, 'deadline', 6000);
}
function interactionTick(): void {
  if (document.hidden) return;
  if (captionStatus.line && !captionLineIsFresh(captionStatus)) {
    captionStatus = { ...captionStatus, line: null };
    syncActivity();
  }
  activityTick();
  if (Date.now() - lastDeadlineCheck >= 1000) { lastDeadlineCheck = Date.now(); checkFocusDeadline(); }
  const protectedNow = protectedInteraction(), now = Date.now();
  if (!expanded && pointerInside && store().settings.hoverExpand && now - hoverEnteredAt >= 180 && !protectedNow) { void perform(() => transitionPanel(true, true)); return; }
  const delay = expandedByHover ? Math.max(1,store().settings.hoverExitDelayMs) : store().settings.idleCollapseMs;
  if (collapsePolicy.update(now,pointerInside,expanded,protectedNow,delay) && now - panelActionAt >= delay) void perform(() => transitionPanel(false));
}
function setPreference(key: keyof Settings, value: unknown): Promise<void> {
  ensureEditing(); if (storage.blocked) return Promise.reject(new Error(t('存储受保护')));
  const attempt = preferenceQueue.then(async () => {
    const previous = structuredClone(store().settings);
    const candidate = { ...previous, [key]: value };
    const next = { ...candidate, ...parsePreferences(candidate as unknown as Record<string, unknown>) } as Settings;
    if (key === 'launchAtLogin') next.launchAtLogin = await bridge.setLogin(Boolean(value));
    try { await bridge.preferences(next); }
    catch (error) {
      if (key === 'launchAtLogin') {
        try { await bridge.setLogin(previous.launchAtLogin); }
        catch (rollback) { throw new Error(`${String(error)}; ${t('登录项回滚失败：','Login preference rollback failed: ')}${String(rollback)}`); }
      }
      try { await bridge.preferences(previous); }
      catch (rollback) { throw new Error(`${String(error)}; ${t('窗口设置回滚失败：','Window preference rollback failed: ')}${String(rollback)}`); }
      throw error;
    }
    // 媒体来源和全部设置共用同一队列，原生迟到结果不会覆盖后来选择。
    store().settings = next; applyVisualPreferences();
    if (key === 'lyricsEnabled') { lyricController.cancel(); mediaKey = ''; void pollMedia(); }
    if (key === 'selectedGifId' || key === 'reduceMotion') await loadSelectedGif();
    if (key === 'autoRefreshCalendars' && !next.autoRefreshCalendars) refreshScheduler.cancel();
    if (key === 'autoCheckUpdates' && next.autoCheckUpdates) { nextAutomaticUpdate = 0; void maybeCheckUpdates(); }
    if (key === 'mediaAmbientStyle' || key === 'reduceMotion') void refreshMediaAmbient();
    if (key === 'claudeCompletionEnabled') void refreshClaudeStatus();
    await persist(); await resizeWindow();
    if (key === 'showLiveCaptions') {
      try { if (next.showLiveCaptions) await startCaption(); else await stopCaption(); }
      catch (error) { toast(String(error)); }
    }
    if (key === 'captionLanguage' && next.showLiveCaptions) {
      try { await restartCaption(); } catch (error) { toast(String(error)); }
    }
    if (key === 'captionDevice' && next.showLiveCaptions) {
      try { await restartCaption(); } catch (error) { toast(String(error)); }
    }
    if (key === 'enabledWidgets' && widgetIds.includes(view as WidgetId) && !next.enabledWidgets.includes(view as WidgetId)) view = 'overview';
    if (key === 'language' || key === 'appearance' || key === 'enabledWidgets' || key === 'globalShortcut' || key === 'savedLayouts') render();
    else updateClock();
  });
  preferenceQueue = attempt.catch(() => {});
  return attempt.catch(error => { if (view === 'settings') render(); throw error; });
}
async function applyAllPreferences(): Promise<void> { applyVisualPreferences(); await bridge.preferences(store().settings); await resizeWindow(); await loadSelectedGif(); }
async function refreshGifs(): Promise<void> {
  try { gifs = await bridge.gifs(); }
  catch (error) { toast(String(error)); return; }
  const select = document.querySelector<HTMLSelectElement>('[data-pref="selectedGifId"]');
  if (select && document.activeElement !== select) {
    select.innerHTML = html`<option value="">${t('默认波形','Default waveform')}</option>${gifs.map(gif => html`<option value="${escape(gif.id)}" ${store().settings.selectedGifId === gif.id ? 'selected' : ''}>${escape(gif.name)}</option>`).join('')}`;
  }
}
async function loadSelectedGif(): Promise<void> {
  const generation = ++gifGeneration; gifData = ''; gifStill = '';
  const id = store().settings.selectedGifId;
  if (!id || reduceMotion()) { updatePillDecorations(); return; }
  try {
    const data = await bridge.readGif(id);
    if (generation !== gifGeneration || !data.startsWith('data:image/gif;base64,')) return;
    const image = new Image(); image.src = data; await image.decode();
    if (generation !== gifGeneration || reduceMotion()) return;
    const canvas = document.createElement('canvas'); canvas.width = Math.min(image.naturalWidth, 256); canvas.height = Math.min(image.naturalHeight, 256);
    canvas.getContext('2d')?.drawImage(image, 0, 0, canvas.width, canvas.height);
    gifStill = canvas.toDataURL('image/png'); gifData = data; updatePillDecorations();
  } catch (error) { if (generation === gifGeneration) toast(String(error)); }
}
function updatePillDecorations(): void {
  if (!expanded && mounted && !contextMenuOpen && !pillGesture.active) render();
}
async function refreshSharedPreferences(): Promise<void> {
  if (sharedPending) return;
  const revision = ++sharedRevision;
  try {
    const value = await bridge.getIslandPreferences();
    if (revision !== sharedRevision || sharedPending) return;
    sharedPreferences = value; sharedReady = true; updateSharedControls();
  } catch (error) {
    if (revision !== sharedRevision || sharedPending) return;
    sharedReady = false;
    updateSharedControls();
    peer.detail = `${t('联动设置读取失败：','Could not read shared preferences: ')}${String(error)}`;
    const text = document.querySelector('#peer-detail'); if (text) text.textContent = peer.detail;
  }
}
function updateSharedControls(): void {
  for (const element of document.querySelectorAll<HTMLInputElement | HTMLSelectElement>('[data-shared]')) {
    element.disabled = !sharedReady || sharedPending > 0;
    if (document.activeElement === element || sharedPending) continue;
    const value = sharedPreferences[element.dataset.shared as keyof IslandPreferences];
    if (element instanceof HTMLInputElement) element.checked = Boolean(value); else element.value = String(value);
  }
}
async function checkUpdates(force: boolean): Promise<boolean> {
  try { updateStatus = await bridge.updates(force); }
  catch (error) {
    const summary = document.querySelector('.update-summary'); if (summary) summary.textContent = `${t('检查更新失败：','Update check failed: ')}${String(error)}`;
    if (force) throw error;
    return false;
  }
  const summary = document.querySelector('.update-summary'); if (summary) summary.textContent = updateStatus.message;
  const open = document.querySelector<HTMLButtonElement>('[data-action="updates-open"]'); if (open) open.disabled = !updateStatus.url;
  return true;
}
async function maybeCheckUpdates(): Promise<void> {
  if (!native || !store().settings.autoCheckUpdates || automaticUpdateBusy || Date.now() < nextAutomaticUpdate) return;
  automaticUpdateBusy = true;
  try {
    const success = await checkUpdates(false);
    nextAutomaticUpdate = Date.now() + (success ? 86400000 : 3600000);
  } finally { automaticUpdateBusy = false; }
}
async function serviceCalendars(): Promise<void> {
  if (!native || storage.blocked || exitGate.pending) return;
  if (calendarServiceBusy) { calendarServiceRequested = true; return; }
  calendarServiceBusy = true;
  try {
    const currentStore = store(), before = calendarSnapshot();
    const refreshed = await refreshScheduler.refresh(before, store().settings.autoRefreshCalendars);
    if (exitGate.pending || storage.blocked || store() !== currentStore || !calendarSourcesCurrent(before)) return;
    let changed = false;
    if (refreshed.updates.length) storage.mutate(candidate => {
      for (const update of refreshed.updates) {
        const current = candidate.calendars.find(source => source.id === update.id && source.path === update.path && source.content === update.previousContent);
        if (current) { current.content = update.content; current.name = update.name; current.importedAt = new Date().toISOString(); changed = true; }
      }
    });
    if (changed) await persist();
    // Worker 完成后再计划提醒；视图更新被取消不能跳过已提交数据的保存。
    if (!await refreshCalendarView()) return;
    if (refreshed.errors.length) { calendarErrors = refreshed.errors.map(error => `${error.path}: ${error.message}`); if (view === 'calendar') toast(calendarErrors.join('\n')); }
    // 刷新完成之后复核当前开关与勿扰；只有实际播放成功才消费提醒。
    const reminder = planReminders(events, store().settings, store().remindedEvents);
    if (reminder.due.length && !exitGate.pending) {
      await bridge.reminder(store().settings.reminderSound);
      store().remindedEvents = [...new Set([...reminder.remindedEvents, ...reminder.newKeys])].slice(-5000);
      // 保存失败也保留内存去重及错误状态，下一轮不会重复响铃。
      const reminderText = `${t('日程提醒：','Calendar reminder: ')}${reminder.due[0].title}${reminder.due.length > 1 ? t(` 等 ${reminder.due.length} 项`, ` and ${reminder.due.length - 1} more`) : ''}`;
      await persist();
      if (store().settings.calendarReminderActivityEnabled) publishActivity(reminderText, 'deadline', 5000);
    }
  } catch (error) { toast(String(error)); }
  finally {
    calendarServiceBusy = false;
    if (calendarServiceRequested) { calendarServiceRequested = false; void serviceCalendars(); }
  }
}
function closeConfirmation(): void { document.querySelector<HTMLDialogElement>('#confirmation-dialog')?.remove(); confirmationAction = null; }
async function confirmAction(title: string, detail: string, confirmed: () => Promise<void>): Promise<void> {
  if (!expanded) { expanded = true; render(); await resizeWindow(); }
  closeConfirmation(); confirmationAction = confirmed;
  const dialog = document.createElement('dialog'); dialog.id = 'confirmation-dialog'; dialog.setAttribute('aria-label', title);
  dialog.innerHTML = html`<h2>${escape(title)}</h2><p>${escape(detail)}</p><div>${button('cancel-action',t('取消'),'','subtle')}${button('confirm-action',t('确认','Confirm'),'','primary')}</div>`;
  dialog.addEventListener('cancel', event => { event.preventDefault(); closeConfirmation(); });
  root.querySelector('.island')!.append(dialog); dialog.showModal(); await bridge.focus();
}
async function refreshCalendarView(): Promise<boolean> {
  const today = dayKey(new Date());
  if (today !== lastToday) {
    if (selectedDay === lastToday) {
      selectedDay = today;
      if (dayKey(month).slice(0, 7) === lastToday.slice(0, 7)) month = new Date(new Date().getFullYear(), new Date().getMonth(), 1);
    }
    lastToday = today;
  }
  if (!await refreshEvents()) return false;
  if (!expanded || !['calendar', 'overview'].includes(view) || composing || exitGate.pending) return true;
  const content = document.querySelector<HTMLElement>('#content');
  if (!content || document.activeElement?.matches('input, textarea, select, [contenteditable]')) return true;
  const focused = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  const focusedAction = focused?.dataset.action;
  const focusedIdentity = focused ? JSON.stringify([focused.dataset.id,focused.dataset.session,focused.dataset.index]) : '';
  const scrollTop = content.scrollTop;
  content.innerHTML = `<div id="content-inner">${renderView()}</div>`; content.scrollTop = scrollTop;
  contentObserver.disconnect(); const inner=content.firstElementChild; if (inner) contentObserver.observe(inner); schedulePanelSize();
  if (focusedAction && focused && !focused.isConnected) {
    const replacement = [...content.querySelectorAll<HTMLElement>('[data-action]')].find(el => el.dataset.action === focusedAction && JSON.stringify([el.dataset.id,el.dataset.session,el.dataset.index])===focusedIdentity);
    replacement?.focus({ preventScroll: true });
  }
  updateClock();
  return true;
}
async function calendarTick(): Promise<void> {
  if (licenseBlocked) return;
  if (native) await serviceCalendars(); else await refreshCalendarView();
  void maybeCheckUpdates();
}
function closeExitDialog(): void {
  const dialog = document.querySelector<HTMLDialogElement>('#exit-dialog');
  dialog?.close(); dialog?.remove();
}
async function cancelExit(): Promise<void> { await bridge.cancelExit(); discardOnExit = false; closeExitDialog(); }
async function beginExit(discard = false): Promise<void> {
  if (composing) { toast(t('请先完成当前中文输入，再退出应用')); return; }
  discardOnExit = discard;
  if (native) await bridge.beginExit(); else await requestExit(discard);
}
async function requestExit(discard = false): Promise<void> {
  if (composing) { await bridge.cancelExit(); toast(t('请先完成当前中文输入，再退出应用')); return; }
  closeExitDialog();
  try {
    await exitGate.request(async () => {
      if (!discard && !storage.blocked) { await preferenceQueue; await persist(); await storage.flush(); }
    }, bridge.confirmExit);
  } catch (error) {
    expanded = true; render();
    await resizeWindow().catch(() => {});
    const dialog = document.createElement('dialog'); dialog.id = 'exit-dialog'; dialog.setAttribute('aria-label', t('保存失败，选择退出方式'));
    dialog.innerHTML = html`<h2>修改还没有保存</h2><p>${escape(error instanceof Error ? error.message : String(error))}</p><p>草稿仍在应用中，你可以继续编辑或重新保存。</p><div>${button('exit-continue', t('继续编辑'), '', 'subtle')}${button('exit-retry', t('重试退出'), '', 'primary')}${button('exit-discard', t('不保存并退出'), '', 'text-button danger')}</div>`;
    dialog.addEventListener('cancel', event => { event.preventDefault(); void perform(cancelExit); });
    root.querySelector('.island')!.append(dialog); dialog.showModal();
    await bridge.focus().catch(() => {});
  }
}
window.addEventListener('beforeunload', event => { if (storage.state.kind === 'error' || storage.state.kind === 'saving' || saveTimer) { event.preventDefault(); event.returnValue = ''; } });
document.addEventListener('visibilitychange', () => {
  root.dataset.background=String(document.hidden);
  if (document.hidden) { root.classList.remove('jelly'); root.style.setProperty('--magnetic-x','0px'); }
  if (document.hidden && saveTimer && !storage.blocked) void persist().catch(() => {});
  if (!document.hidden) { panelActionAt = Date.now(); collapsePolicy.reset(); void perform(pollMedia); void calendarTick(); void refreshSharedPreferences(); if(view==='files') void refreshFileStatuses(); }
  updateClock();
});
window.addEventListener('pagehide',()=>{ lyricController.cancel(); calendarController?.abort(); calendarImportController?.abort(); refreshScheduler.cancel(); calendarClient.dispose(); if (native) void bridge.captionStop().catch(() => {}); });
darkMedia.addEventListener('change', () => { applyVisualPreferences(); });
reducedMedia.addEventListener('change', () => { applyVisualPreferences(); void loadSelectedGif(); updateClock(); });
/** WebView2 有时把页面按 1.6 缩放渲染（系统 125%），导致 CSS 视口变窄、触发紧凑断点。把缩放归一到系统 DPI，保证 800 逻辑宽 = mac 面板宽。 */
async function normalizeZoom(): Promise<void> {
  if (!native) return;
  try {
    const win = getCurrentWebviewWindow();
    const scale = await win.scaleFactor();
    const dpr = window.devicePixelRatio || 1;
    if (Math.abs(scale - dpr) > 0.02) { await win.setZoom(scale / dpr); await new Promise(resolve => setTimeout(resolve, 180)); }
  } catch { /* 缩放失败不影响功能 */ }
}

async function init(): Promise<void> {
  await storage.load();
  view = store().settings.canvasPrimary ? 'canvas' : 'overview';
  await normalizeZoom();
  try {
    applyLicenseStatus(await bridge.licenseStatus());
    if (licenseStatus?.state === 'needsConnection') applyLicenseStatus(await bridge.licenseConnect());
  } catch (error) {
    licenseStatusError = String(error); licenseBlocked = native; toast(t('授权状态读取失败：','License state unavailable: ') + licenseStatusError);
  }
  startLicenseMonitoring();
  let loginError: unknown = null;
  if (native && !storage.blocked) {
    try { store().settings.launchAtLogin = await bridge.getLogin(); }
    catch (error) { loginError = error; }
  }
  mediaSelection.select(store().settings.preferredMediaSourceId); media = mediaSelection.snapshot;
  void refreshCalendarView(); render();
  await perform(applyAllPreferences);
  await perform(() => bridge.subscribe(paths => { void perform(async () => { ensureEditing(); if (storage.blocked) throw new Error(t('存储受保护')); const files = await bridge.inspect(paths); ensureEditing(); storage.mutate(candidate => addFiles(candidate, files)); view = 'files'; expanded = true; render(); await resizeWindow(); await persist(); void refreshFileStatuses(); }); }, toast, () => {
    const discard = discardOnExit; discardOnExit = false; void perform(() => requestExit(discard));
  }, active => { dropActive = active; if (!active) panelActionAt = Date.now(); }, () => { void calendarTick(); }, async action => {
    await perform(async()=>{ await selectView('settings'); if(action==='checkUpdates') { updateStatus=await bridge.updates(true); render(); } });
  }));
  await Promise.all([refreshPeer(), refreshSharedPreferences(), refreshGifs(), perform(pollMedia)]);
  if (loginError) toast(`${t('无法读取登录项：','Could not read launch-at-login state: ')}${String(loginError)}`);
  if (native) {
    try {
      await listen<string>('global-hotkey', () => {
        hotkeyEventCount++;
        if (recordingShortcut || licenseBlocked) return;
        void perform(async () => {
          if (exitGate.pending) return;
          if (expanded) await transitionPanel(false); else await transitionPanel(true);
        });
      });
      hotkeyListenerReady = true;
    } catch (error) {
      hotkeyListenerError = String(error);
      toast(t('全局快捷键监听注册失败：','Could not register the global shortcut listener: ') + hotkeyListenerError);
    }
    try {
      await listen<{ source?: string; id?: string; title?: string; kind?: string; createdAt?: string; expiresAt?: string }>('claude-activity', event => {
        const payload = event.payload;
        if (licenseBlocked || !store().settings.claudeCompletionEnabled || payload.source !== 'claude-code' || !payload.id || !payload.title) return;
        const title = payload.kind === 'failure' ? t('Claude Code 执行失败','Claude Code failed') : t('Claude Code 回复完成','Claude Code response completed');
        publishActivity(title, payload.kind === 'failure' ? 'failure' : 'completion', 6000, 'claude-code', payload.id);
      });
      await listen<string>('claude-receiver-error', event => {
        if (claudeStatus) claudeStatus.lastError = String(event.payload);
      });
    } catch (error) {
      toast(t('Claude Code 接收监听注册失败：','Could not register the Claude Code listener: ') + String(error));
    }
    try {
      await listen<CaptionStatus>('caption-state', event => {
        captionStatus = { ...emptyCaptionStatus(), ...event.payload };
        refreshCaptionStatus();
        syncActivity();
        updateClock();
      });
    } catch (error) {
      toast(t('字幕状态监听注册失败：','Could not register the caption listener: ') + String(error));
    }
    if (store().settings.showLiveCaptions) {
      void startCaption().catch(error => toast(String(error)));
    }
    void maybeCheckUpdates();
    void serviceCalendars();
  }
  setInterval(() => { void perform(pollMedia); }, 1000);
  setInterval(() => { updateClock(); interactionTick(); }, 100);
  setInterval(() => { void refreshPeer(); void refreshSharedPreferences(); }, 5000);
  setInterval(() => { void calendarTick(); }, 30000);
}
void init().catch(error => { if (!mounted) root.textContent = html`XNook 启动失败：${String(error)}`; else toast(String(error)); });
