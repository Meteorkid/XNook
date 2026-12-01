import { test } from 'node:test';
import assert from 'node:assert/strict';
import { canSwitchPeer, peerActionDetail } from '../src/peer-state';

const peer = (installed: boolean, compatible: boolean, running: boolean) => ({
  installed,
  compatible,
  running,
  detail: '状态详情',
});

test('只有已安装且协议兼容时才允许发起切换', () => {
  assert.equal(canSwitchPeer(peer(true, true, true)), true);
  assert.equal(canSwitchPeer(peer(true, true, false)), true);
  assert.equal(canSwitchPeer(peer(false, true, true)), false);
  assert.equal(canSwitchPeer(peer(true, false, true)), false);
  assert.equal(canSwitchPeer(peer(false, false, false)), false);
});

test('未安装和协议不兼容优先给出阻断原因，运行状态不阻断自动拉起', () => {
  assert.equal(peerActionDetail(peer(false, true, false)), '状态详情');
  assert.equal(peerActionDetail(peer(true, false, false)), '状态详情');
  assert.equal(peerActionDetail(peer(true, true, false)), '状态详情');
});

test('空详情时仍有稳定的可读兜底文案', () => {
  const empty = { installed: false, compatible: false, running: false, detail: '' };
  assert.equal(canSwitchPeer(empty), false);
  assert.equal(peerActionDetail(empty), '未找到对方应用');
});
