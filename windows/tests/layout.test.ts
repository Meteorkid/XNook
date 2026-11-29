import { test } from 'node:test';
import assert from 'node:assert/strict';
import { deleteLayout, layoutPresets, moveWidget, moveWidgetBefore, normalizeLayout, presetWidgets, saveLayout, toggleWidget } from '../src/layout';
import type { WidgetId } from '../src/preferences';

test('normalizeLayout 过滤未知与重复项并保持顺序', () => {
  assert.deepEqual(normalizeLayout(['notes', 'unknown', 'media', 'notes', 'files']), ['notes', 'media', 'files']);
  assert.deepEqual(normalizeLayout([]), []);
});

test('moveWidget 只在可见列表内换位，越界不动', () => {
  assert.deepEqual(moveWidget(['media', 'calendar', 'notes'], 'calendar', -1), ['calendar', 'media', 'notes']);
  assert.deepEqual(moveWidget(['media', 'calendar', 'notes'], 'calendar', 1), ['media', 'notes', 'calendar']);
  assert.deepEqual(moveWidget(['media', 'calendar'], 'media', -1), ['media', 'calendar']);
  assert.deepEqual(moveWidget(['media', 'calendar'], 'files', 1), ['media', 'calendar']);
});

test('moveWidgetBefore 支持拖动到目标前/后', () => {
  assert.deepEqual(moveWidgetBefore(['media', 'calendar', 'notes'], 'notes', 'media', true), ['notes', 'media', 'calendar']);
  assert.deepEqual(moveWidgetBefore(['media', 'calendar', 'notes'], 'media', 'notes', false), ['calendar', 'notes', 'media']);
  assert.deepEqual(moveWidgetBefore(['media', 'calendar'], 'calendar', 'calendar', true), ['media', 'calendar']);
});

test('toggleWidget 隐藏后重新显示追加到末尾', () => {
  assert.deepEqual(toggleWidget(['media', 'calendar'], 'calendar'), ['media']);
  assert.deepEqual(toggleWidget(['media'], 'calendar'), ['media', 'calendar']);
});

test('预设只启用方案内组件且顺序固定', () => {
  for (const preset of layoutPresets) {
    assert.deepEqual(presetWidgets(preset.id), preset.widgets);
    assert.equal(new Set(preset.widgets).size, preset.widgets.length);
  }
  assert.deepEqual(presetWidgets('minimal'), ['media', 'notes']);
  assert.deepEqual(presetWidgets('missing'), ['media', 'calendar', 'notes', 'files']);
});

test('saveLayout 新增、同名更新、去重与上限', () => {
  const first = saveLayout([], '我的工作台', ['media', 'notes', 'notes'], 'layout-1');
  assert.deepEqual(first, [{ id: 'layout-1', name: '我的工作台', widgets: ['media', 'notes'] }]);
  const updated = saveLayout(first, '  我的工作台  ', ['calendar', 'notes'], 'layout-2');
  assert.deepEqual(updated, [{ id: 'layout-1', name: '我的工作台', widgets: ['calendar', 'notes'] }]);
  assert.throws(() => saveLayout(first, '   ', ['media'], 'layout-3'), /名称/);
  assert.throws(() => saveLayout(first, '空布局', [], 'layout-3'), /至少/);
  const full = Array.from({ length: 12 }, (_, index) => ({ id: `layout-${index}`, name: `方案 ${index}`, widgets: ['media'] as WidgetId[] }));
  assert.throws(() => saveLayout(full, '第十三个', ['notes'], 'layout-13'), /最多/);
  assert.deepEqual(deleteLayout(full, 'layout-3').map(item => item.id).includes('layout-3'), false);
});
