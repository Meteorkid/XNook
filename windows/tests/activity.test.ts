import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ActivityCenter } from '../src/activity';

test('短提示去重、按顺序展示并在五秒后切换', () => {
  const center = new ActivityCenter(); const now = 1000;
  assert.equal(center.push({ source: 'claude-code', id: 'a', title: '完成' }, now), true);
  assert.equal(center.push({ source: 'claude-code', id: 'a', title: '完成' }, now), false);
  assert.equal(center.push({ source: 'claude-code', id: 'b', title: '下一个' }, now), true);
  assert.equal(center.current?.title, '完成'); assert.equal(center.pendingCount, 1);
  assert.equal(center.tick(now + 4999), false);
  assert.equal(center.tick(now + 5000), true); assert.equal(center.current?.title, '下一个');
  assert.equal(center.tick(now + 10000), true); assert.equal(center.current, null);
});

test('超过展示窗口的排队事件直接丢弃，非法长度与过去时间不接收', () => {
  const center = new ActivityCenter(); const now = 1000;
  assert.equal(center.push({ source: 's', id: 'late', title: '旧', expiresAt: now - 1 }, now), false);
  assert.equal(center.push({ source: 's', id: 'long', title: 'x'.repeat(161) }, now), false);
  center.push({ source: 's', id: 'first', title: '一' }, now);
  center.push({ source: 's', id: 'expired', title: '过期', expiresAt: now + 5000 }, now);
  center.tick(now + 5000);
  assert.equal(center.current, null);
});

test('队列上限为八条且重复推送不会重复展示', () => {
  const center = new ActivityCenter(); const now = 1000;
  for (let index = 0; index < 10; index += 1) center.push({ source: 's', id: String(index), title: String(index) }, now);
  assert.equal(center.pendingCount, 8);
  center.tick(now + 5000); assert.equal(center.current?.title, '2');
});
