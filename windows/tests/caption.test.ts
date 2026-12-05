import { test } from 'node:test';
import assert from 'node:assert/strict';
import { CAPTION_LINE_TTL_MS, captionLineIsFresh, captionLineVisible, captionStatusLabel, resolveCaptionLocale } from '../src/caption';
import type { CaptionStatus } from '../src/bridge';
import { parsePreferences } from '../src/preferences';

const status = (overrides: Partial<CaptionStatus> = {}): CaptionStatus => ({
  state: 'running', locale: 'zh-CN', message: null, lastError: null,
  startedAt: 1000, line: '你好', lineAt: 2000, ...overrides,
});

test('自动字幕语言只跟随系统语言，显式选择不被内容带偏', () => {
  assert.equal(resolveCaptionLocale('auto', 'zh-CN'), 'zh-CN');
  assert.equal(resolveCaptionLocale('auto', 'zh-Hant-TW'), 'zh-CN');
  assert.equal(resolveCaptionLocale('auto', 'en-US'), 'en-US');
  assert.equal(resolveCaptionLocale('zh-CN', 'en-US'), 'zh-CN');
  assert.equal(resolveCaptionLocale('en-US', 'zh-CN'), 'en-US');
});

test('字幕行只在运行中且 8 秒内可见', () => {
  assert.equal(captionLineIsFresh(status(), 2000 + CAPTION_LINE_TTL_MS - 1), true);
  assert.equal(captionLineIsFresh(status(), 2000 + CAPTION_LINE_TTL_MS), false);
  assert.equal(captionLineIsFresh(status({ state: 'failed' }), 2001), false);
  assert.equal(captionLineIsFresh(status({ line: null }), 2001), false);
  assert.equal(captionLineVisible(false, status(), 2001), false);
  assert.equal(captionLineVisible(true, status(), 2001), true);
});

test('字幕状态文案区分运行语言与失败原因', () => {
  const labels = { idle: '未启用', starting: '启动中', running: '监听中', failed: '失败', chinese: '中文', english: 'English' };
  assert.equal(captionStatusLabel(status(), labels), '监听中 · 中文');
  assert.equal(captionStatusLabel(status({ locale: 'en-US' }), labels), '监听中 · English');
  assert.equal(captionStatusLabel(status({ state: 'failed', lastError: '无设备' }), labels), '失败：无设备');
});

test('字幕输出设备会持久化并拒绝控制字符', () => {
  assert.equal(parsePreferences({ captionDevice: '扬声器 (Steam Streaming Speakers)' }).captionDevice, '扬声器 (Steam Streaming Speakers)');
  assert.equal(parsePreferences({}).captionDevice, '');
  assert.throws(() => parsePreferences({ captionDevice: '设备\n注入' }), /captionDevice/);
  assert.throws(() => parsePreferences({ captionDevice: 'x'.repeat(201) }), /captionDevice/);
});
