import { test } from 'node:test';
import assert from 'node:assert/strict';
import { layoutPresets, moveWidget, moveWidgetBefore, normalizeLayout, presetWidgets, toggleWidget } from '../src/layout';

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
