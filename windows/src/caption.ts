import type { CaptionStatus } from './bridge';
import type { CaptionLanguage } from './preferences';

/** 字幕行的保鲜窗口；超过后收起胶囊不再显示上一句，避免误认为仍在识别。 */
export const CAPTION_LINE_TTL_MS = 8_000;

/** 自动模式跟随系统语言；显式选择时永远不根据内容或界面来回切。 */
export function resolveCaptionLocale(preference: CaptionLanguage, systemLocale: string): 'zh-CN' | 'en-US' {
  if (preference === 'zh-CN' || preference === 'en-US') return preference;
  return /^zh(?:-|_)?/i.test(systemLocale) ? 'zh-CN' : 'en-US';
}

export function captionLineIsFresh(status: CaptionStatus, now = Date.now()): boolean {
  return status.state === 'running' && !!status.line && !!status.lineAt && now - status.lineAt < CAPTION_LINE_TTL_MS;
}

export function captionLineVisible(enabled: boolean, status: CaptionStatus, now = Date.now()): boolean {
  return enabled && captionLineIsFresh(status, now);
}

export function captionStatusLabel(status: CaptionStatus, labels: {
  idle: string; starting: string; running: string; failed: string; chinese: string; english: string;
}): string {
  if (status.state === 'running') return `${labels.running} · ${status.locale === 'zh-CN' ? labels.chinese : labels.english}`;
  if (status.state === 'starting') return labels.starting;
  if (status.state === 'failed') return `${labels.failed}${status.lastError ? `：${status.lastError}` : ''}`;
  return labels.idle;
}
