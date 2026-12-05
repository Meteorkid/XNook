import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  canvasLayoutError, canvasTemplateLayout, defaultCanvasLayout, encodeCanvasLibrary,
  isValidCanvasLayout, legacyCanvasLayout, moveCanvasModule, normalizeCanvasLayout,
  parseCanvasLibrary, resizeCanvasModule, saveCanvasProfile, setCanvasModuleVisible,
} from '../src/canvas';

test('12 列模板合法且标准模板按 mac 位置排布', () => {
  for (const kind of ['standard', 'focus', 'media'] as const) assert.equal(canvasLayoutError(canvasTemplateLayout(kind)), null);
  const standard = canvasTemplateLayout('standard');
  const media = standard.items.find(item => item.id === 'media')!;
  assert.deepEqual([media.column, media.row, media.columns, media.rows], [0, 0, 4, 4]);
  const recent = standard.items.find(item => item.id === 'recentTasks')!;
  assert.deepEqual([recent.column, recent.row, recent.columns, recent.rows], [0, 7, 12, 3]);
  assert.equal(standard.items.find(item => item.id === 'notes')?.isVisible, false);
});

test('持久化校验拒绝重叠、越界、重复模块与非法尺寸', () => {
  const layout = defaultCanvasLayout();
  assert.equal(canvasLayoutError(layout), null);
  const overlap = structuredClone(layout);
  const notes = overlap.items.find(item => item.id === 'notes')!;
  Object.assign(notes, { column: 0, row: 0, columns: 4, rows: 4, isVisible: true });
  assert.match(canvasLayoutError(overlap) ?? '', /重叠/);
  const outside = structuredClone(layout);
  outside.items.find(item => item.id === 'media')!.column = 11;
  assert.match(canvasLayoutError(outside) ?? '', /超出范围/);
  const duplicate = structuredClone(layout);
  duplicate.items[1] = duplicate.items[0];
  assert.match(canvasLayoutError(duplicate) ?? '', /重复/);
  const badSize = structuredClone(layout);
  badSize.items.find(item => item.id === 'media')!.columns = 5;
  assert.match(canvasLayoutError(badSize) ?? '', /超出范围/);
});

test('移动发生碰撞时保留目标模块并按视觉顺序避碰', () => {
  const layout = defaultCanvasLayout();
  const withNotes = setCanvasModuleVisible(layout, 'notes', true);
  const moved = moveCanvasModule(withNotes, 'notes', 0, 0);
  assert.equal(canvasLayoutError(moved), null);
  const notes = moved.items.find(item => item.id === 'notes')!;
  assert.deepEqual([notes.column, notes.row], [0, 0]);
  const media = moved.items.find(item => item.id === 'media')!;
  assert.equal(media.isVisible, true);
  assert.notDeepEqual([media.column, media.row], [0, 0]);
});

test('缩放吸附到允许尺寸并关闭内容自适应', () => {
  const layout = canvasTemplateLayout('focus');
  const resized = resizeCanvasModule(layout, 'notes', 8, 6);
  assert.equal(resized.fitsContent, false);
  const notes = resized.items.find(item => item.id === 'notes')!;
  assert.deepEqual([notes.columns, notes.rows], [8, 6]);
  assert.equal(canvasLayoutError(resized), null);
});

test('隐藏模块后可见模块收拢且不重叠，重新显示可回到画布', () => {
  const layout = defaultCanvasLayout();
  const hidden = setCanvasModuleVisible(layout, 'calendar', false);
  assert.equal(hidden.items.find(item => item.id === 'calendar')?.isVisible, false);
  assert.equal(canvasLayoutError(hidden), null);
  const shown = setCanvasModuleVisible(hidden, 'calendar', true);
  assert.equal(shown.items.find(item => item.id === 'calendar')?.isVisible, true);
  assert.equal(canvasLayoutError(shown), null);
});

test('旧版四组件迁移为 2×2 加任务区，非法尺寸归一化', () => {
  const legacy = legacyCanvasLayout(['media', 'calendar', 'notes', 'files'], true);
  assert.equal(canvasLayoutError(legacy), null);
  const media = legacy.items.find(item => item.id === 'media')!;
  assert.deepEqual([media.column, media.row, media.columns], [0, 0, 6]);
  const tray = legacy.items.find(item => item.id === 'tray')!;
  assert.deepEqual([tray.column, tray.row], [0, 4]);
  const notes = legacy.items.find(item => item.id === 'notes')!;
  assert.deepEqual([notes.column, notes.row], [6, 4]);
  const current = legacy.items.find(item => item.id === 'currentTask')!;
  assert.deepEqual([current.row, current.columns], [8, 12]);
  const broken = defaultCanvasLayout();
  broken.items.find(item => item.id === 'media')!.columns = 5;
  const normalized = normalizeCanvasLayout(broken);
  assert.equal(canvasLayoutError(normalized), null);
  assert.equal(normalized.items.find(item => item.id === 'media')!.columns, 6);
});

test('布局方案库最多 50 套、名称唯一、导入导出互通', () => {
  const layout = defaultCanvasLayout();
  const profiles = Array.from({ length: 50 }, (_, index) => ({ id: `profile-${index}`, name: `方案 ${index}`, configuration: structuredClone(layout) }));
  assert.throws(() => saveCanvasProfile(profiles, '新方案', layout, 'profile-50'), /最多保存 50/);
  assert.throws(() => saveCanvasProfile(profiles.slice(0, 10), '方案 1', layout, 'new'), /同名/);
  const saved = saveCanvasProfile(profiles.slice(0, 10), ' 新方案 ', layout, 'new');
  assert.equal(saved.at(-1)?.name, '新方案');
  const encoded = encodeCanvasLibrary(saved);
  const parsed = parseCanvasLibrary(encoded);
  assert.deepEqual(parsed, saved);
  assert.equal(isValidCanvasLayout(parsed[0].configuration), true);
});

test('导入拒绝重复标识、重复名称和非法布局', () => {
  const layout = defaultCanvasLayout();
  const base = { version: 1, profiles: [{ id: 'a', name: 'A', configuration: layout }] };
  assert.equal(parseCanvasLibrary(JSON.stringify(base)).length, 1);
  assert.throws(() => parseCanvasLibrary(JSON.stringify({ ...base, profiles: [...base.profiles, ...base.profiles] })), /重复/);
  const invalid = structuredClone(layout) as unknown as { items: { column: number }[] };
  invalid.items[0].column = 99;
  assert.throws(() => parseCanvasLibrary(JSON.stringify({ version: 1, profiles: [{ id: 'a', name: 'A', configuration: invalid }] })), /无效数据/);
});
