/**
 * 12 列画布布局模型，对齐 macOS 1.5.0 的 PanelLayoutConfiguration。
 *
 * 模块位置以 12 列网格为坐标；尺寸只允许 4/6/8/12 列与 3/4/6/8 行。
 * 持久化边界严格拒绝重叠与非法尺寸，编辑操作才做避碰归一化。
 */
export const canvasModuleIds = ['media', 'calendar', 'notes', 'tray', 'currentTask', 'recentTasks'] as const;
export type CanvasModuleId = typeof canvasModuleIds[number];
export const canvasColumnCount = 12;
export const canvasMaximumRows = 64;
export const canvasAllowedColumns = [4, 6, 8, 12] as const;
export const canvasAllowedRows = [3, 4, 6, 8] as const;
export const canvasMaximumProfiles = 50;
export const canvasMaximumNameLength = 40;
export const canvasMaximumLibraryBytes = 512 * 1024;

export const canvasMinimumRows: Record<CanvasModuleId, number> = {
  media: 4, calendar: 4, notes: 4, tray: 3, currentTask: 3, recentTasks: 3,
};

export interface CanvasPlacement {
  id: CanvasModuleId;
  column: number;
  row: number;
  columns: number;
  rows: number;
  isVisible: boolean;
}
export interface CanvasLayout {
  version: 1;
  items: CanvasPlacement[];
  /** mac 模板可启用内容自适应；Windows 使用固定网格行高，保留字段用于互通。 */
  fitsContent?: boolean;
}
export interface CanvasProfile { id: string; name: string; configuration: CanvasLayout }
export interface CanvasTemplate { id: 'standard' | 'focus' | 'media'; label: string; labelEn: string; summary: string; summaryEn: string }

export const canvasTemplates: CanvasTemplate[] = [
  { id: 'standard', label: '标准三组件', labelEn: 'Standard Trio', summary: '媒体、日历与文件托盘并排，任务放在下方。', summaryEn: 'Media, calendar and tray side by side, tasks below.' },
  { id: 'focus', label: '专注任务', labelEn: 'Task Focus', summary: '当前任务与笔记并排，最近任务放在下方。', summaryEn: 'Current task and notes side by side, recent tasks below.' },
  { id: 'media', label: '轻量媒体', labelEn: 'Lightweight Media', summary: '全宽媒体组件，集中查看播放内容。', summaryEn: 'A full-width media module for playback.' },
];

const moduleId = (value: unknown): value is CanvasModuleId => typeof value === 'string' && (canvasModuleIds as readonly string[]).includes(value);
const integer = (value: unknown): value is number => typeof value === 'number' && Number.isInteger(value);
const record = (value: unknown): value is Record<string, unknown> => typeof value === 'object' && value !== null && !Array.isArray(value);
const clone = <T>(value: T): T => structuredClone(value);

const hiddenItem = (id: CanvasModuleId): CanvasPlacement => ({
  id, column: 0, row: 0, columns: 4, rows: Math.max(4, canvasMinimumRows[id]), isVisible: false,
});
const emptyItems = (): CanvasPlacement[] => canvasModuleIds.map(hiddenItem);

export function canvasOverlaps(left: CanvasPlacement, right: CanvasPlacement): boolean {
  return left.column < right.column + right.columns && right.column < left.column + left.columns
    && left.row < right.row + right.rows && right.row < left.row + left.rows;
}

/** 严格校验持久化布局；返回错误文本，合法时返回 null。 */
export function canvasLayoutError(layout: unknown): string | null {
  if (!record(layout) || layout.version !== 1 || !Array.isArray(layout.items)) return '布局版本或结构无效';
  if (layout.fitsContent !== undefined && typeof layout.fitsContent !== 'boolean') return '布局内容适配标记无效';
  if (layout.items.length !== canvasModuleIds.length) return '布局必须包含全部模块';
  const seen = new Set<string>();
  for (const raw of layout.items) {
    if (!record(raw) || !moduleId(raw.id) || seen.has(raw.id)) return '布局模块标识重复或无效';
    seen.add(raw.id);
    const minimum = canvasMinimumRows[raw.id];
    if (!integer(raw.column) || !integer(raw.row) || !integer(raw.columns) || !integer(raw.rows)
      || !canvasAllowedColumns.includes(raw.columns as 4 | 6 | 8 | 12)
      || !canvasAllowedRows.includes(raw.rows as 3 | 4 | 6 | 8)
      || raw.rows < minimum || raw.column < 0 || raw.column > canvasColumnCount - raw.columns
      || raw.row < 0 || raw.row > canvasMaximumRows - raw.rows || typeof raw.isVisible !== 'boolean') return '布局尺寸或位置超出范围';
  }
  const visible = (layout.items as CanvasPlacement[]).filter(item => item.isVisible);
  for (let index = 0; index < visible.length; index += 1) {
    for (const other of visible.slice(index + 1)) {
      if (canvasOverlaps(visible[index], other)) return '布局模块互相重叠';
    }
  }
  return null;
}

export function isValidCanvasLayout(layout: unknown): layout is CanvasLayout {
  return canvasLayoutError(layout) === null;
}

const visualOrder = (left: CanvasPlacement, right: CanvasPlacement): number => {
  if (left.row !== right.row) return left.row - right.row;
  if (left.column !== right.column) return left.column - right.column;
  return left.id.localeCompare(right.id, 'en');
};

function firstAvailable(item: CanvasPlacement, occupied: readonly CanvasPlacement[], startingAt = 0): CanvasPlacement | null {
  for (let position = startingAt; position < canvasMaximumRows * canvasColumnCount; position += 1) {
    const candidate = { ...item, column: position % canvasColumnCount, row: Math.floor(position / canvasColumnCount) };
    if (candidate.column + candidate.columns > canvasColumnCount || candidate.row + candidate.rows > canvasMaximumRows) continue;
    if (!occupied.some(other => canvasOverlaps(candidate, other))) return candidate;
  }
  return null;
}

function stacked(ordered: readonly CanvasPlacement[], priority?: CanvasModuleId): CanvasPlacement[] {
  const fixed = ordered.find(item => item.id === priority);
  const result: CanvasPlacement[] = fixed ? [{ ...fixed }] : [];
  for (const original of ordered) {
    if (original.id === priority) continue;
    let placed: CanvasPlacement | null = null;
    for (let row = 0; row <= canvasMaximumRows - original.rows; row += 1) {
      const candidate = { ...original, row };
      if (!result.some(other => canvasOverlaps(candidate, other))) { placed = candidate; break; }
    }
    if (placed) result.push(placed);
  }
  return result;
}

function packed(ordered: readonly CanvasPlacement[]): CanvasPlacement[] {
  const result: CanvasPlacement[] = [];
  let start = 0;
  for (const original of ordered) {
    const placed = firstAvailable(original, result, start);
    if (!placed) return stacked(ordered);
    result.push(placed);
    start = placed.row * canvasColumnCount + placed.column + 1;
  }
  return result;
}

/** 尺寸取可容纳的下一档，位置夹到边界，然后按视觉顺序避碰。 */
export function normalizeCanvasLayout(layout: CanvasLayout, priority?: CanvasModuleId): CanvasLayout {
  const source = new Map(layout.items.map(item => [item.id, item]));
  const unique: CanvasPlacement[] = canvasModuleIds.map(id => {
    const original = source.get(id) ?? hiddenItem(id);
    const columns = canvasAllowedColumns.find(value => value >= original.columns) ?? 12;
    const rows = canvasAllowedRows.find(value => value >= Math.max(original.rows, canvasMinimumRows[id])) ?? 8;
    return {
      ...original,
      columns, rows,
      column: Math.min(Math.max(original.column, 0), canvasColumnCount - columns),
      row: Math.min(Math.max(original.row, 0), canvasMaximumRows - rows),
    } satisfies CanvasPlacement;
  });
  const ordered = unique.filter(item => item.isVisible).sort((left, right) => {
    if (left.id === priority && right.id !== priority) return -1;
    if (right.id === priority && left.id !== priority) return 1;
    return visualOrder(left, right);
  });
  let placed: CanvasPlacement[] = [];
  for (const item of ordered) {
    if (placed.some(other => canvasOverlaps(item, other))) {
      const available = firstAvailable(item, placed);
      if (!available) { placed = stacked(ordered, priority); break; }
      placed.push(available);
    } else placed.push({ ...item });
  }
  for (const placement of placed) {
    const index = unique.findIndex(item => item.id === placement.id);
    if (index >= 0) unique[index] = placement;
  }
  return { version: 1, fitsContent: layout.fitsContent, items: unique };
}

export function moveCanvasModule(layout: CanvasLayout, id: CanvasModuleId, column: number, row: number): CanvasLayout {
  const next = clone(layout);
  const item = next.items.find(candidate => candidate.id === id);
  if (!item) return next;
  item.column = column; item.row = row;
  return normalizeCanvasLayout(next, id);
}

export function resizeCanvasModule(layout: CanvasLayout, id: CanvasModuleId, columns: number, rows: number): CanvasLayout {
  const next = clone(layout);
  const item = next.items.find(candidate => candidate.id === id);
  if (!item) return next;
  item.columns = columns; item.rows = rows;
  next.fitsContent = false;
  return normalizeCanvasLayout(next, id);
}

export function setCanvasModuleVisible(layout: CanvasLayout, id: CanvasModuleId, visible: boolean): CanvasLayout {
  const next = clone(layout);
  const item = next.items.find(candidate => candidate.id === id);
  if (!item || item.isVisible === visible) return next;
  item.isVisible = visible;
  let normalized = normalizeCanvasLayout(next, visible ? id : undefined);
  if (!visible) {
    const packedItems = packed(normalized.items.filter(candidate => candidate.isVisible).sort(visualOrder));
    const byId = new Map(packedItems.map(candidate => [candidate.id, candidate]));
    normalized.items = normalized.items.map(candidate => byId.get(candidate.id) ?? candidate);
  }
  return normalized;
}

export function reorderCanvasModule(layout: CanvasLayout, id: CanvasModuleId, offset: number): CanvasLayout {
  const normalized = normalizeCanvasLayout(layout);
  const ordered = normalized.items.filter(item => item.isVisible).sort(visualOrder);
  const index = ordered.findIndex(item => item.id === id);
  if (index < 0 || offset === 0) return normalized;
  const destination = Math.min(Math.max(index + offset, 0), ordered.length - 1);
  if (destination === index) return normalized;
  const [item] = ordered.splice(index, 1);
  ordered.splice(destination, 0, item);
  const packedItems = packed(ordered);
  const byId = new Map(packedItems.map(candidate => [candidate.id, candidate]));
  normalized.items = normalized.items.map(candidate => byId.get(candidate.id) ?? candidate);
  return normalizeCanvasLayout(normalized);
}

export function canvasLayoutSignature(layout: CanvasLayout): string {
  return `${layout.version}|${[...layout.items].sort((a, b) => a.id.localeCompare(b.id, 'en'))
    .map(item => `${item.id}:${item.column},${item.row},${item.columns},${item.rows},${item.isVisible}`).join('|')}`
    + (layout.fitsContent === true ? '|fitsContent=1' : '');
}

function templateItems(kind: CanvasTemplate['id']): CanvasPlacement[] {
  const items = emptyItems();
  const show = (id: CanvasModuleId, column: number, row: number, columns: number, rows: number): void => {
    const item = items.find(candidate => candidate.id === id)!;
    Object.assign(item, { column, row, columns, rows, isVisible: true });
  };
  if (kind === 'standard') {
    show('media', 0, 0, 4, 4); show('calendar', 4, 0, 4, 4); show('tray', 8, 0, 4, 4);
    show('currentTask', 0, 4, 12, 3); show('recentTasks', 0, 7, 12, 3);
  } else if (kind === 'focus') {
    show('currentTask', 0, 0, 6, 4); show('notes', 6, 0, 6, 4); show('recentTasks', 0, 4, 12, 3);
  } else show('media', 0, 0, 12, 4);
  return items;
}

export function canvasTemplateLayout(kind: CanvasTemplate['id']): CanvasLayout {
  return { version: 1, fitsContent: true, items: templateItems(kind) };
}

/** mac 旧版“已启用组件”迁移：四组件时 2×2，少组件时横向等分。 */
export function legacyCanvasLayout(enabledWidgets: readonly string[], showHistory = true): CanvasLayout {
  const primary: CanvasModuleId[] = ['media', 'calendar', 'tray', 'notes'];
  const enabled = primary.filter(id => enabledWidgets.includes(id === 'tray' ? 'files' : id));
  const items = emptyItems();
  if (enabled.length === 4) {
    enabled.forEach((id, index) => Object.assign(items.find(item => item.id === id)!, {
      column: (index % 2) * 6, row: Math.floor(index / 2) * 4, columns: 6, rows: 4, isVisible: true,
    }));
  } else if (enabled.length) {
    const columns = canvasColumnCount / enabled.length;
    enabled.forEach((id, index) => Object.assign(items.find(item => item.id === id)!, {
      column: index * columns, row: 0, columns, rows: 4, isVisible: true,
    }));
  }
  const taskRow = enabled.length === 4 ? 8 : enabled.length ? 4 : 0;
  Object.assign(items.find(item => item.id === 'currentTask')!, { column: 0, row: taskRow, columns: 12, rows: 3, isVisible: true });
  Object.assign(items.find(item => item.id === 'recentTasks')!, { column: 0, row: taskRow + 3, columns: 12, rows: 3, isVisible: showHistory });
  return normalizeCanvasLayout({ version: 1, items });
}

export const defaultCanvasLayout = (): CanvasLayout => canvasTemplateLayout('standard');

const nameKey = (name: string): string => name.trim().toLocaleLowerCase();
const profileId = (value: unknown): value is string => typeof value === 'string' && !!value.trim() && value.length <= 64;
const byteLength = (content: string): number => new TextEncoder().encode(content).length;

export function canvasProfileNameError(name: string, existing: readonly CanvasProfile[], excluding?: string): string | null {
  const trimmed = name.trim();
  if (!trimmed) return '请输入布局方案名称';
  if (trimmed.length > canvasMaximumNameLength) return `布局方案名称不能超过 ${canvasMaximumNameLength} 个字符`;
  if (/[\u0000-\u001f\u007f]/.test(trimmed)) return '布局方案名称不能包含换行或控制字符';
  if (existing.some(profile => profile.id !== excluding && nameKey(profile.name) === nameKey(trimmed))) return '已有同名布局方案';
  return null;
}

export function saveCanvasProfile(existing: readonly CanvasProfile[], name: string, layout: CanvasLayout, id: string): CanvasProfile[] {
  const error = canvasProfileNameError(name, existing);
  if (error) throw new Error(error);
  if (existing.length >= canvasMaximumProfiles) throw new Error(`最多保存 ${canvasMaximumProfiles} 套布局方案`);
  if (!isValidCanvasLayout(layout)) throw new Error('当前布局无效，无法保存');
  const next = [...existing, { id, name: name.trim(), configuration: clone(layout) }];
  if (byteLength(JSON.stringify({ version: 1, profiles: next })) > canvasMaximumLibraryBytes) throw new Error('布局方案库超过 512 KiB 上限');
  return next;
}

export const deleteCanvasProfile = (existing: readonly CanvasProfile[], id: string): CanvasProfile[] => existing.filter(profile => profile.id !== id);

/** 解析 mac 同格式的 {version:1, profiles:[{id,name,configuration}]}。 */
export function parseCanvasLibrary(content: string): CanvasProfile[] {
  if (byteLength(content) > canvasMaximumLibraryBytes) throw new Error('布局方案文件超过 512 KiB 上限');
  let value: unknown;
  try { value = JSON.parse(content); } catch { throw new Error('布局方案文件不是有效的 JSON'); }
  if (!record(value) || value.version !== 1 || !Array.isArray(value.profiles)) throw new Error('布局方案版本或结构不受支持');
  if (value.profiles.length > canvasMaximumProfiles) throw new Error(`最多导入 ${canvasMaximumProfiles} 套布局方案`);
  const seenIds = new Set<string>(), seenNames = new Set<string>();
  const profiles: CanvasProfile[] = [];
  for (const raw of value.profiles) {
    if (!record(raw) || !profileId(raw.id) || typeof raw.name !== 'string' || !isValidCanvasLayout(raw.configuration)) throw new Error('布局方案包含无效数据');
    const name = raw.name.trim(), key = name.toLocaleLowerCase();
    if (!name || name.length > canvasMaximumNameLength || /[\u0000-\u001f\u007f]/.test(name) || seenNames.has(key)) throw new Error('布局方案名称无效或重复');
    if (seenIds.has(raw.id)) throw new Error('布局方案标识重复');
    seenIds.add(raw.id); seenNames.add(key);
    profiles.push({ id: raw.id, name, configuration: clone(raw.configuration) });
  }
  return profiles;
}

export function encodeCanvasLibrary(profiles: readonly CanvasProfile[]): string {
  const content = JSON.stringify({ version: 1, profiles }, null, 2);
  if (byteLength(content) > canvasMaximumLibraryBytes) throw new Error('布局方案库超过 512 KiB 上限');
  return content;
}

/** 校验 store 内方案库；返回错误文本，合法时返回 null。 */
export function canvasProfilesError(value: unknown): string | null {
  if (!Array.isArray(value) || value.length > canvasMaximumProfiles) return '布局方案数量超出上限';
  const ids = new Set<string>(), names = new Set<string>();
  for (const raw of value) {
    if (!record(raw) || !profileId(raw.id) || typeof raw.name !== 'string') return '布局方案结构无效';
    const name = raw.name.trim(), key = name.toLocaleLowerCase();
    if (!name || name.length > canvasMaximumNameLength || /[\u0000-\u001f\u007f]/.test(name)) return '布局方案名称无效';
    if (ids.has(raw.id) || names.has(key)) return '布局方案标识或名称重复';
    if (!isValidCanvasLayout(raw.configuration)) return '布局方案布局无效';
    ids.add(raw.id); names.add(key);
  }
  if (byteLength(JSON.stringify({ version: 1, profiles: value })) > canvasMaximumLibraryBytes) return '布局方案库超过 512 KiB 上限';
  return null;
}
