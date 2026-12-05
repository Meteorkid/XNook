export const widgetIds = ['media', 'calendar', 'notes', 'files'] as const;
export type WidgetId = typeof widgetIds[number];
export type BackgroundStyle = 'solid' | 'black' | 'light' | 'glass';
export type MediaAmbientStyle = 'off' | 'glow' | 'dynamicBlur';
export type CaptionLanguage = 'auto' | 'zh-CN' | 'en-US';
export interface SavedLayout { id: string; name: string; widgets: WidgetId[]; }
export interface Preferences {
  appearance: 'dark' | 'light' | 'system'; backgroundStyle: BackgroundStyle;
  mediaAmbientStyle: MediaAmbientStyle; language: 'auto' | 'zh' | 'en';
  panelWidth: number; panelHeight: number; islandWidth: number; islandHeight: number; lyricsIslandWidth: number; lyricsIslandHeight: number;
  canvasPrimary: boolean;
  enabledWidgets: WidgetId[]; showHistory: boolean; historyLimit: number;
  hoverExpand: boolean; scrollExpand: boolean; hoverExitDelayMs: number; idleCollapseMs: number;
  reduceMotion: boolean; jellyIntensity: 'off' | 'low' | 'medium' | 'high'; magnetic: boolean; hideCursor: boolean;
  showTicker: boolean; tickerSpeed: number; selectedGifId: string | null;
  showLiveCaptions: boolean; captionLanguage: CaptionLanguage; captionDevice: string;
  activityNotificationsEnabled: boolean; claudeCompletionEnabled: boolean; calendarReminderActivityEnabled: boolean;
  reminderEnabled: boolean; reminderLeadMinutes: number; reminderSound: 'default' | 'asterisk' | 'exclamation';
  quietHoursEnabled: boolean; quietHoursStart: string; quietHoursEnd: string; autoRefreshCalendars: boolean;
  autoCheckUpdates: boolean; launchAtLogin: boolean; visibleOnAllDesktops: boolean;
  globalShortcut: string | null; savedLayouts: SavedLayout[];
}
export const defaultPreferences: Preferences = {
  appearance: 'dark', backgroundStyle: 'solid', mediaAmbientStyle: 'glow', language: 'auto', panelWidth: 800, panelHeight: 590, islandWidth: 253, islandHeight: 40,
  lyricsIslandWidth: 263, lyricsIslandHeight: 62, canvasPrimary: true, enabledWidgets: [...widgetIds], showHistory: true, historyLimit: 3,
  hoverExpand: false, scrollExpand: true, hoverExitDelayMs: 200, idleCollapseMs: 1000,
  reduceMotion: false, jellyIntensity: 'medium', magnetic: true, hideCursor: false, showTicker: true, tickerSpeed: 25, selectedGifId: null,
  showLiveCaptions: false, captionLanguage: 'auto', captionDevice: '',
  activityNotificationsEnabled: true, claudeCompletionEnabled: false, calendarReminderActivityEnabled: true,
  reminderEnabled: false, reminderLeadMinutes: 5, reminderSound: 'default', quietHoursEnabled: false, quietHoursStart: '22:00', quietHoursEnd: '07:00',
  autoRefreshCalendars: true, autoCheckUpdates: true, launchAtLogin: false, visibleOnAllDesktops: false, globalShortcut: null, savedLayouts: [],
};
const ranges: Partial<Record<keyof Preferences, [number, number, boolean?]>> = {
  panelWidth: [160, 1200], panelHeight: [160, 1000], islandWidth: [40, 600], islandHeight: [8, 120],
  lyricsIslandWidth: [60, 800], lyricsIslandHeight: [10, 160], historyLimit: [1, 20, true],
  hoverExitDelayMs: [0, 10000, true], idleCollapseMs: [0, 600000, true], tickerSpeed: [1, 200], reminderLeadMinutes: [0, 1440, true],
};
const enums: Partial<Record<keyof Preferences, string[]>> = { appearance: ['dark', 'light', 'system'],
  backgroundStyle: ['solid', 'black', 'light', 'glass'], mediaAmbientStyle: ['off', 'glow', 'dynamicBlur'],
  language: ['auto', 'zh', 'en'], jellyIntensity: ['off', 'low', 'medium', 'high'], reminderSound: ['default', 'asterisk', 'exclamation'],
  captionLanguage: ['auto', 'zh-CN', 'en-US'] };
export function parsePreferences(source: Record<string, unknown>): Preferences {
  const result = structuredClone(defaultPreferences);
  for (const key of Object.keys(defaultPreferences) as (keyof Preferences)[]) {
    if (source[key] === undefined) continue;
    const value = source[key], range = ranges[key], options = enums[key];
    let valid = true;
    if (range) valid = typeof value === 'number' && Number.isFinite(value) && value >= range[0] && value <= range[1] && (!range[2] || Number.isInteger(value));
    else if (options) valid = typeof value === 'string' && options.includes(value);
    else if (key === 'enabledWidgets') valid = Array.isArray(value) && value.every(item => widgetIds.includes(item as WidgetId)) && new Set(value).size === value.length;
    else if (key === 'selectedGifId') valid = value === null || typeof value === 'string' && !!value.trim() && !value.includes('\0') && value.length <= 4096;
    else if (key === 'quietHoursStart' || key === 'quietHoursEnd') valid = typeof value === 'string' && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value);
    else if (key === 'captionDevice') valid = typeof value === 'string' && value.length <= 200
      && !/[\r\n\0]/.test(value);
    else if (key === 'globalShortcut') valid = value === null || typeof value === 'string' && value.length <= 64
      && /^(?:(?:Ctrl|Alt|Shift|Win)\+){1,4}(?:[A-Z0-9]|F(?:[1-9]|1\d|2[0-4])|Space)$/.test(value)
      && (value.includes('Ctrl') || value.includes('Alt') || value.includes('Win'));
    else if (key === 'savedLayouts') valid = validSavedLayouts(value);
    else valid = typeof value === 'boolean';
    if (!valid) throw new Error(`设置 ${key} 无效，已阻止覆盖原件`);
    (result as unknown as Record<string, unknown>)[key] = structuredClone(value);
  }
  return result;
}
function validSavedLayouts(value: unknown): boolean {
  if (!Array.isArray(value) || value.length > 12) return false;
  const ids = new Set<string>();
  for (const item of value) {
    if (!item || typeof item !== 'object') return false;
    const { id, name, widgets } = item as Partial<SavedLayout>;
    if (typeof id !== 'string' || !/^[a-z0-9-]{1,40}$/.test(id) || ids.has(id)) return false;
    if (typeof name !== 'string' || !name.trim() || name.length > 24 || name.includes('\0')) return false;
    if (!Array.isArray(widgets) || !widgets.length || widgets.length > 4) return false;
    if (new Set(widgets).size !== widgets.length || !widgets.every(widget => widgetIds.includes(widget))) return false;
    ids.add(id);
  }
  return true;
}
export function windowSize(settings: Preferences, expanded: boolean, ticker: boolean): { width: number; height: number } {
  return expanded ? { width: settings.panelWidth, height: settings.panelHeight }
    : ticker ? { width: settings.lyricsIslandWidth, height: settings.lyricsIslandHeight }
      : { width: settings.islandWidth, height: settings.islandHeight };
}
export function resolvedAppearance(mode: Preferences['appearance'], systemDark: boolean): 'dark' | 'light' {
  return mode === 'system' ? systemDark ? 'dark' : 'light' : mode;
}
/** 背景预设优先于应用外观；玻璃始终使用深色文字令牌。 */
export function effectiveAppearance(settings: Pick<Preferences, 'appearance' | 'backgroundStyle'>, systemDark: boolean): 'dark' | 'light' {
  if (settings.backgroundStyle === 'black' || settings.backgroundStyle === 'glass') return 'dark';
  if (settings.backgroundStyle === 'light') return 'light';
  return resolvedAppearance(settings.appearance, systemDark);
}
/** 向内形变，不借用原生窗口外的绘制空间；强度仍有独立幅度。 */
export function jellyScale(intensity: Preferences['jellyIntensity']): number {
  return { off: 1, low: .985, medium: .96, high: .93 }[intensity];
}
export function magneticOffset(pointerFromCenter: number, frameWidth: number, islandWidth: number): number {
  if (![pointerFromCenter, frameWidth, islandWidth].every(Number.isFinite)) return 0;
  const available = Math.max(0, Math.min(6, (frameWidth - islandWidth) / 2));
  return Math.max(-available, Math.min(available, pointerFromCenter * .035));
}
export interface InteractionState { editing: boolean; composing: boolean; selection: boolean; menu: boolean; dragging: boolean; fileDrop: boolean }
export const protectsPanel = (state: InteractionState): boolean => Object.values(state).some(Boolean);
export class CollapsePolicy {
  private outsideSince: number | null = null;
  update(now: number, inside: boolean, expanded: boolean, protectedInteraction: boolean, delay: number): boolean {
    if (!expanded || inside || protectedInteraction || delay === 0) { this.outsideSince = null; return false; }
    if (this.outsideSince === null) this.outsideSince = now;
    return now - this.outsideSince >= delay;
  }
  reset(): void { this.outsideSince = null; }
}
