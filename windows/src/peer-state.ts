import type { PeerStatus } from './bridge';

/**
 * The user may attempt a handover when the peer is both installed and
 * protocol-compatible. A stopped peer is intentionally still actionable:
 * island-link starts the registered executable before transferring display.
 */
export function canSwitchPeer(peer: PeerStatus): boolean {
  return peer.installed && peer.compatible;
}

/** Short, stable reason used by button titles and accessible descriptions. */
export function peerActionDetail(peer: PeerStatus): string {
  if (!peer.installed) return peer.detail || '未找到对方应用';
  if (!peer.compatible) return peer.detail || '对方协议版本不兼容';
  return peer.running ? peer.detail || '对方正在运行，可切换' : peer.detail || '切换时将启动对方';
}
