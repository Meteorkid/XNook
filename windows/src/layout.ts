import { widgetIds, type SavedLayout, type WidgetId } from './preferences';

export interface LayoutPreset { id: string; label: string; labelEn: string; widgets: WidgetId[] }

/** 内置布局方案：只包含启用的组件，顺序即概览网格顺序。 */
export const layoutPresets: LayoutPreset[] = [
  { id: 'balanced', label: '均衡', labelEn: 'Balanced', widgets: ['media', 'calendar', 'notes', 'files'] },
  { id: 'music', label: '音乐优先', labelEn: 'Music first', widgets: ['media', 'notes', 'files', 'calendar'] },
  { id: 'focus', label: '效率', labelEn: 'Focus', widgets: ['calendar', 'notes', 'files', 'media'] },
  { id: 'minimal', label: '极简', labelEn: 'Minimal', widgets: ['media', 'notes'] },
];

const isWidget = (value: string): value is WidgetId => (widgetIds as readonly string[]).includes(value);

/** 过滤未知与重复项，保持调用方顺序；不自动补全隐藏组件。 */
export function normalizeLayout(order: readonly string[]): WidgetId[] {
  const seen = new Set<WidgetId>();
  return order.filter((id): id is WidgetId => isWidget(id) && !seen.has(id) && !!seen.add(id));
}

/** 在“可见组件”范围内上下移动；隐藏组件不参与排序。 */
export function moveWidget(order: readonly WidgetId[], id: WidgetId, delta: number): WidgetId[] {
  const next = [...order];
  const from = next.indexOf(id);
  if (from < 0 || delta === 0) return next;
  const to = from + delta;
  if (to < 0 || to >= next.length) return next;
  next.splice(to, 0, ...next.splice(from, 1));
  return next;
}

/** 拖动排序：把 id 放到 targetId 之前（before=true）或之后。 */
export function moveWidgetBefore(order: readonly WidgetId[], id: WidgetId, targetId: WidgetId, before: boolean): WidgetId[] {
  if (id === targetId) return [...order];
  const next = order.filter(item => item !== id);
  const target = next.indexOf(targetId);
  if (target < 0) return [...order];
  next.splice(before ? target : target + 1, 0, id);
  return next;
}

/** 显示/隐藏组件；重新显示时追加到末尾。 */
export function toggleWidget(order: readonly WidgetId[], id: WidgetId): WidgetId[] {
  return order.includes(id) ? order.filter(item => item !== id) : [...order, id];
}

export function presetWidgets(presetId: string): WidgetId[] {
  return layoutPresets.find(preset => preset.id === presetId)?.widgets ?? [...widgetIds];
}

/** 保存当前可见组件为命名方案；同名方案原地更新，最多保留 12 个。 */
export function saveLayout(existing: readonly SavedLayout[], name: string, widgets: readonly WidgetId[], id: string): SavedLayout[] {
  const clean = normalizeLayout(widgets);
  if (!clean.length) throw new Error('布局至少需要一个组件');
  const trimmed = name.trim().slice(0, 24);
  if (!trimmed) throw new Error('方案名称不能为空');
  const index = existing.findIndex(layout => layout.name.toLocaleLowerCase() === trimmed.toLocaleLowerCase());
  if (index < 0 && existing.length >= 12) throw new Error('最多保存 12 个布局方案');
  const layout: SavedLayout = { id: index >= 0 ? existing[index].id : id, name: trimmed, widgets: clean };
  const next = [...existing];
  if (index >= 0) next[index] = layout; else next.push(layout);
  return next;
}

export const deleteLayout = (existing: readonly SavedLayout[], id: string): SavedLayout[] =>
  existing.filter(layout => layout.id !== id);
