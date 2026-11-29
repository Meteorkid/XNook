import { widgetIds, type WidgetId } from './preferences';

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
